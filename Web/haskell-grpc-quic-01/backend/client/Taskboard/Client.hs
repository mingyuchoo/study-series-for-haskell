{-| 같은 gRPC 호출을 HTTP/2(TCP)와 HTTP/3(QUIC) 어느 쪽으로도 보낼 수 있는 클라이언트.
http2와 http3 라이브러리가 같은 요청/응답 타입을 쓰므로 연결만 다르고 나머지는 같습니다.
-}
module Taskboard.Client (
    ClientTls (..),
    loadClientTls,
    Transport (..),
    Channel (..),
    withChannel,
    hideTeardownNoise,
    unary,
    serverStream,
    GrpcError (..),
    HttpResponse (..),
    http,
) where

import Control.Exception (Exception (..), throwIO)
import Control.Monad (unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Builder (byteString)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isInfixOf)
import Data.ProtoLens (Message, decodeMessage, encodeMessage)
import Data.Text qualified as T
import Data.X509.CertificateStore (CertificateStore, readCertificateStore)
import GHC.Conc (getUncaughtExceptionHandler, setUncaughtExceptionHandler)
import Network.HTTP.Semantics (TokenHeaderTable, tokenKey)
import Network.HTTP.Semantics.Client qualified as H
import Network.HTTP.Types (Header, Method, statusCode)
import Network.HTTP2.Client qualified as H2
import Network.HTTP3.Client qualified as H3
import Network.QUIC.Client qualified as Quic
import Network.QUIC.Internal qualified as Quic
import Network.Run.TCP (runTCPClient)
import Network.Socket (SocketOption (NoDelay), setSocketOption)
import Network.TLS qualified as Tls
import System.FilePath ((</>))
import Taskboard.Interface.Grpc qualified as Grpc
import Taskboard.Transport.Http2Tls (withHttp2Config)

data ClientTls = ClientTls
    { ca :: CertificateStore
    , identity :: Maybe Tls.Credential
    -- ^ 브라우저처럼 인증서 없이 연결하려면 'Nothing'.
    }

-- | @ca.crt@와, 이름이 있으면 @이름.crt@, @이름.key@를 읽습니다.
loadClientTls :: FilePath -> Maybe String -> IO ClientTls
loadClientTls directory name = do
    ca <- readCertificateStore (directory </> "ca.crt") >>= maybe (unreadable "ca.crt") pure
    identity <- traverse credential name
    pure ClientTls{..}
  where
    credential base =
        Tls.credentialLoadX509 (directory </> base <> ".crt") (directory </> base <> ".key")
            >>= either (const (unreadable (base <> ".crt"))) pure
    unreadable file = throwIO (userError (directory </> file <> " 를 읽을 수 없습니다"))

data Transport = H2 | H3
    deriving stock (Eq, Show)

-- | 열려 있는 연결 하나. 여러 스레드에서 함께 쓸 수 있습니다.
newtype Channel = Channel {request :: forall a. H.Request -> (H.Response -> IO a) -> IO a}

-- | 서버는 @127.0.0.1@에 있고 인증서의 이름은 @localhost@라고 봅니다.
withChannel :: Transport -> ClientTls -> Int -> (Channel -> IO a) -> IO a
withChannel transport tls port body = case transport of
    H2 -> runTCPClient "127.0.0.1" (show port) $ \socket -> do
        -- 없으면 HEADERS 뒤의 작은 DATA가 서버의 지연 ACK를 기다려 호출마다 40ms쯤 늦어집니다.
        setSocketOption socket NoDelay 1
        context <- Tls.contextNew socket tcpParams
        Tls.handshake context
        withHttp2Config context socket $ \config ->
            H2.run H2.defaultClientConfig{H2.authority = authority} config $ \send _ -> body (Channel send)
    H3 -> Quic.run quicConfig $ \connection ->
        H3.run connection H3.defaultClientConfig{H3.authority = authority} H3.defaultConfig $ \send _ ->
            body (Channel send)
  where
    authority = "localhost:" <> show port
    hooks = Tls.defaultClientHooks{Tls.onCertificateRequest = const (pure tls.identity)}
    tcpParams =
        (Tls.defaultParamsClient "localhost" "")
            { Tls.clientShared = Tls.defaultShared{Tls.sharedCAStore = tls.ca}
            , Tls.clientHooks = hooks{Tls.onSuggestALPN = pure (Just ["h2"])}
            }
    quicConfig =
        Quic.defaultClientConfig
            { Quic.ccServerName = "127.0.0.1"
            , Quic.ccServerNameOverride = Just "localhost"
            , Quic.ccPortName = show port
            , Quic.ccALPN = \_ -> pure (Just ["h3"])
            , Quic.ccCAStore = tls.ca
            , Quic.ccTlsHooks = hooks
            }

{-| 열린 스트림을 두고 HTTP/3 연결을 끊으면 quic의 보조 스레드들이 종료 신호를 알 수 없는 오류로
감싸 stderr에 찍습니다. 정상적인 종료이므로 그 메시지만 감춥니다. 프로그램 시작 때 한 번 부릅니다.
-}
hideTeardownNoise :: IO ()
hideTeardownNoise = do
    report <- getUncaughtExceptionHandler
    setUncaughtExceptionHandler $ \problem -> unless (isTeardown (fromException problem)) (report problem)
  where
    isTeardown = \case
        Just (Quic.BadThingHappen cause) -> "KilledByThreadManager" `isInfixOf` show cause
        _ -> False

newtype GrpcError = GrpcError Grpc.Status
    deriving stock (Eq, Show)

instance Exception GrpcError where
    displayException (GrpcError status) = show status.code <> ": " <> T.unpack status.message

-- | 응답 메시지가 하나인 호출. 실패하면 'GrpcError'를 던집니다.
unary :: (Message request, Message response) => Channel -> ByteString -> request -> IO response
unary channel method message = do
    received <- newIORef Nothing
    serverStream channel method message (writeIORef received . Just)
    readIORef received >>= maybe (throwIO (GrpcError (Grpc.Status Grpc.Internal "빈 응답입니다"))) pure

-- | 메시지가 도착할 때마다 처리합니다. 스트림이 정상으로 끝나면 돌아옵니다.
serverStream :: (Message request, Message response) => Channel -> ByteString -> request -> (response -> IO ()) -> IO ()
serverStream Channel{request} method message onMessage =
    request (H.requestBuilder "POST" path headers (byteString (Grpc.frame (encodeMessage message)))) $ \response -> do
        let responseHeaders = fields (H.responseHeaders response)
            -- 다음 프레임이 다 모일 때까지 조각을 잇지 않아, 큰 메시지도 다시 복사하지 않습니다.
            loop needed size chunks = do
                chunk <- H.getResponseBodyChunk response
                let total = size + B.length chunk
                if
                    | B.null chunk -> pure ()
                    | total < needed -> loop needed total (chunk : chunks)
                    | otherwise -> do
                        let (frames, rest) = Grpc.unframe (B.concat (reverse (chunk : chunks)))
                        mapM_ (deliver . (.body)) frames
                        loop (Grpc.frameSize rest) (B.length rest) [rest]
        loop 0 0 []
        trailers <- maybe [] fields <$> H.getResponseTrailers response
        case Grpc.statusFromHeaders (trailers <> responseHeaders) of
            Just (Grpc.Status Grpc.Ok _) -> pure ()
            Just status -> throwIO (GrpcError status)
            Nothing ->
                throwIO . GrpcError . Grpc.Status Grpc.Unknown $
                    "grpc-status가 없습니다 (HTTP " <> T.pack (show (statusCode <$> H.responseStatus response)) <> ")"
  where
    path = "/taskboard.v1.TaskService/" <> method
    headers = [("content-type", "application/grpc"), ("te", "trailers")]
    deliver bytes = case decodeMessage bytes of
        Left reason -> throwIO (GrpcError (Grpc.Status Grpc.Internal (T.pack reason)))
        Right decoded -> onMessage decoded

data HttpResponse = HttpResponse
    { status :: Int
    , headers :: [Header]
    , body :: ByteString
    }
    deriving stock (Show)

-- | gRPC가 아닌 일반 HTTP 요청. 본문은 끝까지 읽습니다.
http :: Channel -> Method -> ByteString -> [Header] -> ByteString -> IO HttpResponse
http Channel{request} method path headers body =
    request (H.requestBuilder method path headers (byteString body)) $ \response -> do
        let readAll chunks = do
                chunk <- H.getResponseBodyChunk response
                if B.null chunk then pure (B.concat (reverse chunks)) else readAll (chunk : chunks)
        content <- readAll []
        pure
            HttpResponse
                { status = maybe 0 statusCode (H.responseStatus response)
                , headers = fields (H.responseHeaders response)
                , body = content
                }

fields :: TokenHeaderTable -> [Header]
fields (list, _) = [(tokenKey token, value) | (token, value) <- list]
