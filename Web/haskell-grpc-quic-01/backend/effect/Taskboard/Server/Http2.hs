{-| HTTP/2 어댑터: TCP + TLS. 공개 포트, mTLS 로그인 포트, 네이티브 gRPC 포트가 모두
이 코드를 쓰고 'Endpoint'와 클라이언트 인증서 정책만 다릅니다.
-}
module Taskboard.Server.Http2 (listen, serve) where

import Control.Concurrent.STM
import Control.Exception (Exception (..), SomeException, bracketOnError, finally, throwIO, try)
import Control.Monad (void)
import Network.HTTP2.Server qualified as H2
import Network.Run.TCP qualified as Tcp
import Network.Socket hiding (Debug, listen, socket)
import Network.Socket qualified as Socket
import Network.TLS qualified as Tls
import System.Timeout (timeout)
import Taskboard.Interface.Identity (commonName)
import Taskboard.Server.Config (Address (..), addressText)
import Taskboard.Server.Handler
import Taskboard.Server.Log (Level (..), shown)
import Taskboard.Server.Reply (toResponse)
import Taskboard.Server.Site (Site (..))
import Taskboard.Server.Tls
import Taskboard.Transport.Http2Tls (withHttp2Config)

-- | 포트 0으로 열어도 실제 포트를 안내할 수 있도록 소켓을 먼저 엽니다.
listen :: Address -> IO (Socket, PortNumber)
listen address = do
    info <- getAddrInfo (Just hints) (Just (show address.ip)) (Just (show address.port))
    case info of
        [] -> failed "주소를 해석할 수 없습니다"
        first : _ ->
            try (bracketOnError (openSocket first) close (bound first)) >>= \case
                Left problem -> failed (displayException (problem :: IOError))
                Right opened -> pure opened
  where
    hints = defaultHints{addrFlags = [AI_NUMERICHOST, AI_NUMERICSERV, AI_PASSIVE], addrSocketType = Stream}
    failed reason = throwIO (userError (addressText address <> "/tcp 를 열 수 없습니다: " <> reason))
    bound info socket = do
        setSocketOption socket ReuseAddr 1
        withFdSocket socket setCloseOnExecIfNeeded
        bind socket (addrAddress info)
        Socket.listen socket 1024
        port <- socketPort socket
        pure (socket, port)

-- | 취소되면 새 연결을 받지 않고 열린 연결도 바로 닫습니다.
serve :: Site -> TlsMaterial -> ClientCertificate -> Endpoint -> Socket -> IO ()
serve site material policy endpoint socket =
    Tcp.runTCPServerWithSocketAndSettings settings socket $ \connection -> do
        setSocketOption connection NoDelay 1
        result <- syncOnly (serveConnection site params endpoint connection)
        case result of
            Right () -> pure ()
            Left problem -> site.logger Debug ("HTTP/2 연결 종료: " <> shown (problem :: SomeException))
  where
    settings = Tcp.defaultServerSettings{Tcp.settingsGracefulShutdownTimeout = Just 0}
    params = tcpParams policy material

serveConnection :: Site -> Tls.ServerParams -> Endpoint -> Socket -> IO ()
serveConnection site params endpoint socket = do
    context <- Tls.contextNew socket params
    handshaken <- timeout 10_000_000 (Tls.handshake context)
    case handshaken of
        Nothing -> site.logger Debug "TLS 핸드셰이크 시간 초과"
        Just () -> do
            protocol <- Tls.getNegotiatedProtocol context
            if protocol == Just "h2"
                then do
                    certificate <- (>>= commonName) <$> Tls.getClientCertificateChain context
                    withHttp2Config context socket $ \config ->
                        H2.run H2.defaultServerConfig config (respondWith certificate)
                else Tls.sendData context http1Refusal
            void (syncOnly (Tls.bye context))
  where
    respondWith certificate request _ respond = do
        reply <- handle site endpoint certificate request
        finished <- newTVarIO False
        response <- toResponse (readTVar finished >>= check) reply
        -- 스트림이 닫히면 respond가 돌아오므로, 그때 열려 있던 Watch도 끝냅니다.
        respond response [] `finally` atomically (writeTVar finished True)
    http1Refusal =
        "HTTP/1.1 505 HTTP Version Not Supported\r\nconnection: close\r\ncontent-length: 0\r\n\r\n"
