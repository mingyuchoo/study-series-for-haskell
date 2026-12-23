-- | 세션 쿠키의 문자열 표현.
module Taskboard.Interface.SessionCookie (toSetCookie, fromHeaders) where

import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Maybe (listToMaybe)
import Data.Text.Encoding (decodeLatin1, encodeUtf8)
import Taskboard.Domain.Session

-- | @__Host-@ 접두사가 붙은 쿠키는 HTTPS에서만, 하위 도메인 공유 없이 설정됩니다.
name :: ByteString
name = "__Host-session"

toSetCookie :: SessionToken -> ByteString
toSetCookie token =
    name
        <> "="
        <> encodeUtf8 (revealToken token)
        <> "; Path=/; Max-Age="
        <> BC.pack (show sessionSeconds)
        <> "; Secure; HttpOnly; SameSite=Strict"

-- | HTTP/2와 HTTP/3는 Cookie 헤더를 여러 개로 나눠 보낼 수 있어 모두 살펴봅니다.
fromHeaders :: [ByteString] -> Maybe SessionToken
fromHeaders headers = do
    raw <- listToMaybe [BC.drop 1 value | pair <- pairs, let (key, value) = BC.break (== '=') pair, key == name]
    either (const Nothing) Just (parseToken (decodeLatin1 raw))
  where
    pairs = map BC.strip (concatMap (BC.split ';') headers)
