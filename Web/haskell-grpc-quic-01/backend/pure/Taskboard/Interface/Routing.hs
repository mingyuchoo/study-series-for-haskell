-- | HTTP 요청을 어디로 보낼지 결정하는 순수 규칙. 모든 전송이 함께 사용합니다.
module Taskboard.Interface.Routing (
    loginPath,
    contentSecurityPolicy,
    RequestKind (..),
    classify,
    assetKey,
    contentTypeFor,
    matchesEtag,
    altSvc,
) where

import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Char (toLower)
import Data.Maybe (fromMaybe)

-- | 브라우저가 mTLS 로그인을 시작하는 경로.
loginPath :: ByteString
loginPath = "/login"

-- | 화면은 자기 출처와, 세션을 갱신하는 로그인 출처에만 연결할 수 있습니다.
contentSecurityPolicy :: ByteString -> ByteString
contentSecurityPolicy loginOrigin =
    "default-src 'self'; connect-src 'self' " <> loginOrigin <> "; frame-ancestors 'none'; base-uri 'none'"

data RequestKind
    = GrpcWeb
    | -- | 본문이 base64인 gRPC-Web.
      GrpcWebText
    | Grpc
    | Asset
    deriving stock (Eq, Show)

classify :: Maybe ByteString -> RequestKind
classify contentType
    | "application/grpc-web-text" `BC.isPrefixOf` mime = GrpcWebText
    | "application/grpc-web" `BC.isPrefixOf` mime = GrpcWeb
    | mime == "application/grpc" || "application/grpc+" `BC.isPrefixOf` mime = Grpc
    | otherwise = Asset
  where
    mime = BC.map toLower . BC.strip . BC.takeWhile (/= ';') $ fromMaybe "" contentType

-- | URL 경로를 자산 키로 바꿉니다. 확장자가 없는 경로는 SPA 화면이므로 index.html입니다.
assetKey :: ByteString -> ByteString
assetKey path
    | BC.elem '.' fileName = key
    | otherwise = "index.html"
  where
    key = BC.dropWhile (== '/') (BC.takeWhile (/= '?') path)
    fileName = BC.takeWhileEnd (/= '/') key

contentTypeFor :: ByteString -> ByteString
contentTypeFor key = case BC.takeWhileEnd (/= '.') key of
    "html" -> "text/html; charset=utf-8"
    "js" -> "text/javascript; charset=utf-8"
    "css" -> "text/css; charset=utf-8"
    "svg" -> "image/svg+xml"
    "json" -> "application/json"
    "map" -> "application/json"
    "png" -> "image/png"
    "ico" -> "image/x-icon"
    "woff2" -> "font/woff2"
    _ -> "application/octet-stream"

-- | @If-None-Match@ 값에 이 ETag가 있는지. 명세대로 약한 비교를 하므로 @W/@는 무시합니다.
matchesEtag :: ByteString -> ByteString -> Bool
matchesEtag etag header = any (matches . BC.strip) (BC.split ',' header)
  where
    matches candidate = candidate == "*" || fromMaybe candidate (BC.stripPrefix "W/" candidate) == etag

-- | 같은 포트의 UDP에서 HTTP/3를 제공한다고 알리는 Alt-Svc 값.
altSvc :: Int -> ByteString
altSvc port = "h3=\":" <> BC.pack (show port) <> "\"; ma=3600"
