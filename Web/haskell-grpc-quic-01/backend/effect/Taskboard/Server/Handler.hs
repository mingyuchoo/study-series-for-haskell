{-| HTTP 요청 → 응답. HTTP/2와 HTTP/3 리스너가 모두 이 함수를 부르며, 리스너마다
다른 점은 'Endpoint'로 나타냅니다.
-}
module Taskboard.Server.Handler (Endpoint (..), handle, syncOnly) where

import Control.Exception (SomeAsyncException (..), SomeException, fromException, throwIO, try)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Network.HTTP.Semantics (tokenFoldedKey)
import Network.HTTP.Semantics.Error (HTTPError (BadThingHappen))
import Network.HTTP.Semantics.Server qualified as H
import Network.HTTP.Types qualified as H
import System.Timeout (timeout)
import Taskboard.Application.Sessions (signIn)
import Taskboard.Interface.Grpc qualified as Grpc
import Taskboard.Interface.Identity (Transport (..))
import Taskboard.Interface.Routing (RequestKind (..))
import Taskboard.Interface.Routing qualified as Routing
import Taskboard.Interface.SessionCookie qualified as SessionCookie
import Taskboard.Server.Assets (StoredAsset (..), lookupAsset)
import Taskboard.Server.Log (Level (..), shown)
import Taskboard.Server.Reply
import Taskboard.Server.Service (Outcome (..), call)
import Taskboard.Server.Site

data Endpoint
    = {-| 브라우저의 첫 접속(HTTP/2). 세션 쿠키로 인증하고, 값이 있으면 @Alt-Svc@로
      HTTP/3를 광고합니다.
      -}
      Public (Maybe ByteString)
    | {-| 클라이언트 인증서 필수(HTTP/2). 로그인하면 세션 쿠키를 발급합니다. 브라우저가
      인증서를 낼 수 있도록 HTTP/3를 광고하지 않아 TCP에 머물게 합니다.
      -}
      Mtls
    | -- | 네이티브 gRPC 전용(HTTP/2). 클라이언트 인증서 필수.
      GrpcOnly
    | -- | HTTP/3. 네이티브 gRPC, gRPC-Web, 정적 파일을 모두 처리합니다.
      Quic
    deriving stock (Eq, Show)

-- | 요청 본문 상한. 이 API의 메시지는 모두 작습니다.
maxRequestBytes :: Int
maxRequestBytes = 64 * 1024

handle :: Site -> Endpoint -> Maybe Text -> H.Request -> IO Reply
handle site endpoint certificate request = do
    result <- syncOnly (route site endpoint certificate request)
    withAltSvc <$> case result of
        Right reply -> pure reply
        Left problem -> do
            site.logger Error ("요청을 처리하지 못했습니다: " <> shown problem)
            pure (empty H.internalServerError500)
  where
    withAltSvc reply = case endpoint of
        Public (Just value) -> Reply{status = reply.status, headers = ("alt-svc", value) : reply.headers, body = reply.body}
        _ -> reply

-- | 비동기 예외(스레드 취소)는 그대로 흘려보냅니다.
syncOnly :: IO a -> IO (Either SomeException a)
syncOnly action =
    try action >>= \case
        Left problem | Just (SomeAsyncException _) <- fromException problem -> throwIO problem
        result -> pure result

route :: Site -> Endpoint -> Maybe Text -> H.Request -> IO Reply
route site endpoint certificate request = case (kind, endpoint) of
    (Asset, GrpcOnly) -> pure (empty H.unsupportedMediaType415)
    (Asset, _)
        | path == Routing.loginPath -> login site endpoint certificate method
        | method `elem` ["GET", "HEAD"] -> pure (asset site method (header "if-none-match") path)
        | otherwise -> pure (empty H.methodNotAllowed405)
    -- 원본과 같은 계약입니다. TCP의 네이티브 gRPC는 전용 포트가 맡습니다.
    (Grpc, Quic) -> rpc GrpcOverHttp3
    (Grpc, GrpcOnly) -> rpc GrpcOverHttp2
    (Grpc, _) -> pure nativeElsewhere
    (_, Quic) -> rpc GrpcWebOverHttp3
    (_, GrpcOnly) -> pure (empty H.unsupportedMediaType415)
    (_, _) -> rpc GrpcWebOverTcp
  where
    method = fromMaybe "" (H.requestMethod request)
    path = B.takeWhile (/= 0x3F) (fromMaybe "/" (H.requestPath request))
    kind = Routing.classify (header "content-type")
    header name = lookup name headers
    headers = [(tokenFoldedKey token, value) | (token, value) <- fst (H.requestHeaders request)]
    cookies = [value | ("cookie", value) <- headers]
    nativeElsewhere =
        (empty H.unsupportedMediaType415){body = Full (encodeUtf8 "네이티브 gRPC는 전용 gRPC 포트나 HTTP/3를 사용하세요")}
    rpc transport
        | method /= "POST" = pure (empty H.methodNotAllowed405)
        | otherwise =
            readBody request >>= \case
                Nothing -> pure (empty H.requestEntityTooLarge413)
                Just raw -> do
                    outcome <- syncOnly $ limited $ do
                        caller <- identify site certificate cookies transport
                        case decodeBody kind raw >>= Grpc.singleMessage of
                            Left problem -> pure (Failure problem)
                            Right message -> call site.service caller path message
                    encodeOutcome site kind <$> either (internal site) pure outcome
    limited action = case header "grpc-timeout" >>= Grpc.parseTimeout of
        Nothing -> action
        Just micros -> fromMaybe (Failure (Grpc.Status Grpc.DeadlineExceeded "")) <$> timeout micros action

-- | 내부 사정은 로그에만 남기고 호출자에게는 드러내지 않습니다.
internal :: Site -> SomeException -> IO Outcome
internal site problem = Failure <$> internalStatus site problem

internalStatus :: Site -> SomeException -> IO Grpc.Status
internalStatus site problem = do
    case fromException problem of
        Just lost | not (wrapped lost) -> site.logger Debug ("응답 중에 연결이 끊겼습니다: " <> shown lost)
        _ -> site.logger Error ("서버 내부 오류: " <> shown problem)
    pure (Grpc.Status Grpc.Internal "서버 내부 오류입니다")
  where
    -- 라이브러리가 뜻밖의 예외를 감싼 것은 연결 문제가 아니므로 숨기지 않습니다.
    wrapped = \case BadThingHappen _ -> True; _ -> False

decodeBody :: RequestKind -> ByteString -> Either Grpc.Status ByteString
decodeBody GrpcWebText raw =
    maybe (Left (Grpc.Status Grpc.Internal "base64 본문이 올바르지 않습니다")) Right (Grpc.decodeBase64Chunks raw)
decodeBody _ raw = Right raw

-- | 상한을 넘으면 'Nothing'.
readBody :: H.Request -> IO (Maybe ByteString)
readBody request = go 0 []
  where
    go size chunks = do
        chunk <- H.getRequestBodyChunk request
        let total = size + B.length chunk
        if
            | B.null chunk -> pure (Just (B.concat (reverse chunks)))
            | total > maxRequestBytes -> pure Nothing
            | otherwise -> go total (chunk : chunks)

{-| 네이티브 gRPC는 상태를 HTTP 트레일러로, gRPC-Web은 본문의 마지막 프레임으로
보냅니다. 메시지 없이 실패하면 둘 다 응답 헤더에 담습니다(Trailers-Only).
-}
encodeOutcome :: Site -> RequestKind -> Outcome -> Reply
encodeOutcome site kind outcome = case outcome of
    Failure problem -> reply (Grpc.statusHeaders problem) NoBody
    Single message
        | native -> reply [] (Streamed (\send _ -> Grpc.statusHeaders Grpc.ok <$ send (Grpc.frame message)))
        | otherwise -> reply [] (Full (encoded (Grpc.frame message <> Grpc.trailerFrame Grpc.ok)))
    Stream run -> reply [] $ Streamed $ \send gone -> do
        result <- syncOnly (run (send . encoded . B.concat . map Grpc.frame) gone)
        final <- either (internalStatus site) pure result
        if native
            then pure (Grpc.statusHeaders final)
            else [] <$ send (encoded (Grpc.trailerFrame final))
  where
    native = kind == Grpc
    encoded = if kind == GrpcWebText then Grpc.encodeBase64 else id
    reply extra body = Reply{status = H.ok200, headers = ("content-type", contentType) : extra, body}
    contentType = case kind of
        Grpc -> "application/grpc"
        GrpcWebText -> "application/grpc-web-text+proto"
        _ -> "application/grpc-web+proto"

login :: Site -> Endpoint -> Maybe Text -> H.Method -> IO Reply
login site endpoint certificate method
    | method /= "GET" = pure (empty H.methodNotAllowed405)
    | endpoint /= Mtls = pure (redirect site.loginUrl [])
    | otherwise = case certificate of
        Nothing -> pure (empty H.forbidden403){body = Full (encodeUtf8 "클라이언트 인증서에 CN이 없습니다")}
        Just name -> do
            token <- signIn site.sessions name
            pure (redirect site.uiUrl [("set-cookie", SessionCookie.toSetCookie token)])

redirect :: ByteString -> [H.Header] -> Reply
redirect url extra =
    Reply{status = H.seeOther303, headers = [("location", url), ("cache-control", "no-store")] <> extra, body = NoBody}

asset :: Site -> H.Method -> Maybe ByteString -> ByteString -> Reply
asset site method known path = case lookupAsset site.assets path of
    Nothing -> empty H.notFound404
    Just found
        | maybe False (Routing.matchesEtag found.etag) known ->
            Reply{status = H.notModified304, headers = validated found, body = NoBody}
        | otherwise ->
            Reply
                { status = H.ok200
                , headers = ("content-type", found.contentType) : validated found
                , body = if method == "HEAD" then NoBody else Full found.content
                }
  where
    validated found = ("etag", found.etag) : assetHeaders site
