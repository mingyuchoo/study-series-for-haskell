{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.Http
  ( errorResponse
  , isSafeRelativePath
  , jsonResponse
  , lookupQueryParam
  , noContent
  , staticFile
  ) where

import Data.Aeson (encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

import Network.HTTP.Types (Header, Status, status200, status204)
import Network.HTTP.Types.Header (hContentType)
import Network.Wai (Request (..), Response, responseFile, responseLBS)

import System.FilePath ((</>))

jsonResponse :: Status -> [Header] -> LBS.ByteString -> Response
jsonResponse status extraHeaders =
  responseLBS
    status
    ( (hContentType, "application/json; charset=utf-8")
        : ("Access-Control-Allow-Origin", "*")
        : extraHeaders
    )

errorResponse :: Status -> T.Text -> Response
errorResponse status message = jsonResponse status [] (encode (object ["error" .= message]))

noContent :: [Header] -> Response
noContent headers = responseLBS status204 headers LBS.empty

staticFile :: FilePath -> ByteString -> FilePath -> Response
staticFile assetsDir contentType fileName =
  responseFile
    status200
    [(hContentType, contentType), ("Access-Control-Allow-Origin", "*")]
    (assetsDir </> fileName)
    Nothing

lookupQueryParam :: ByteString -> Request -> Maybe T.Text
lookupQueryParam key request =
  case lookup key (queryString request) of
    Just (Just raw) | not (T.null decoded) -> Just decoded
      where
        decoded = TE.decodeUtf8 raw
    _ -> Nothing

isSafeRelativePath :: [T.Text] -> Bool
isSafeRelativePath segments =
  not (null segments) && all validSegment segments
  where
    validSegment segment =
      not (T.null segment)
        && segment /= "."
        && segment /= ".."
        && not (T.isInfixOf "/" segment)
        && not (T.isInfixOf "\\" segment)
