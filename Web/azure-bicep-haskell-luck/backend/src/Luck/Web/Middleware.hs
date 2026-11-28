{-# LANGUAGE OverloadedStrings #-}

module Luck.Web.Middleware
    ( RateLimiter
    , corsMiddleware
    , newRateLimiter
    , rateLimit
    , securityHeaders
    ) where

import           Data.Aeson                  (encode, object, (.=))
import           Data.ByteString             (ByteString)
import qualified Data.ByteString.Char8       as BS
import           Data.IORef                  (IORef, atomicModifyIORef', newIORef)
import qualified Data.Map.Strict             as Map
import           Data.Text                   (Text)
import           Data.Time.Clock
    ( NominalDiffTime
    , UTCTime
    , diffUTCTime
    , getCurrentTime
    )
import           Network.HTTP.Types          (hContentType, status429)
import           Network.HTTP.Types.Header    (Header)
import           Network.Wai
import           Network.Wai.Middleware.Cors
    ( CorsResourcePolicy (..)
    , cors
    , simpleCorsResourcePolicy
    )


securityHeaders :: Bool -> Middleware
securityHeaders isProd app req respond =
  app req (respond . mapResponseHeaders addSecure)
  where
    addSecure existing =
      existing ++ filter (\(k, _) -> k `notElem` map fst existing) secure
    secure :: [Header]
    secure = base ++ [hsts | isProd]
    base =
      [ ("X-Content-Type-Options", "nosniff")
      , ("X-Frame-Options", "DENY")
      , ("Referrer-Policy", "no-referrer")
      , ("Content-Security-Policy", csp)
      ]
    csp =
      "default-src 'self'; \
      \script-src 'self'; \
      \style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; \
      \font-src 'self' https://fonts.gstatic.com https://cdn.jsdelivr.net data:; \
      \img-src 'self' data:; \
      \connect-src 'self'; \
      \object-src 'none'; \
      \base-uri 'self'; \
      \frame-ancestors 'none'"
    hsts = ("Strict-Transport-Security", "max-age=31536000; includeSubDomains")


corsMiddleware :: [ByteString] -> Middleware
corsMiddleware origins = cors (const (Just policy))
  where
    policy =
      simpleCorsResourcePolicy
        { corsOrigins = case origins of
            [] -> Nothing
            os -> Just (os, True)
        , corsRequestHeaders = ["Authorization", "Content-Type"]
        , corsMethods = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
        }


type RateLimiter = IORef (Map.Map ByteString [UTCTime])

windowSecs :: NominalDiffTime
windowSecs = 60

maxHits :: Int
maxHits = 10

newRateLimiter :: IO RateLimiter
newRateLimiter = newIORef Map.empty

rateLimit :: RateLimiter -> Middleware
rateLimit ref app req respond
  | isAuthPath (pathInfo req) = do
      now <- getCurrentTime
      allowed <- atomicModifyIORef' ref (step now (clientKey req))
      if allowed then app req respond else respond tooMany
  | otherwise = app req respond

step :: UTCTime -> ByteString -> Map.Map ByteString [UTCTime] -> (Map.Map ByteString [UTCTime], Bool)
step now key m =
  let recent = filter (\t -> diffUTCTime now t < windowSecs) (Map.findWithDefault [] key m)
   in if length recent >= maxHits
        then (Map.insert key recent m, False)
        else (Map.insert key (now : recent) m, True)

isAuthPath :: [Text] -> Bool
isAuthPath ("api" : "auth" : _) = True
isAuthPath _                    = False

clientKey :: Request -> ByteString
clientKey req =
  case lookup "X-Forwarded-For" (requestHeaders req) >>= lastIp of
    Just ip -> ip
    Nothing -> BS.pack (show (remoteHost req))
  where
    lastIp v =
      case reverse (filter (not . BS.null) (map (BS.filter (/= ' ')) (BS.split ',' v))) of
        (ip : _) -> Just ip
        []       -> Nothing

tooMany :: Response
tooMany =
  responseLBS
    status429
    [(hContentType, "application/json;charset=utf-8")]
    (encode (object ["message" .= ("요청이 너무 많습니다. 잠시 후 다시 시도하세요." :: Text)]))
