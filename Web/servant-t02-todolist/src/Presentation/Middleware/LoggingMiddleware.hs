module Presentation.Middleware.LoggingMiddleware
  ( loggingMiddleware
  ) where

import Control.Exception (SomeException, try)

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 (unpack)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime, getCurrentTime)

import Flow ((<|))

import Network.HTTP.Types (statusCode)
import Network.Wai
  ( Middleware
  , Request
  , Response
  , getRequestBodyChunk
  , pathInfo
  , requestHeaders
  , requestMethod
  , responseHeaders
  , responseStatus
  , setRequestBodyChunks
  )
import Network.Wai qualified as Wai (rawQueryString)

import System.IO (hFlush, stdout)

loggingMiddleware :: Middleware
loggingMiddleware app req sendResponse = do
  time <- getCurrentTime
  logSection "REQUEST" time
  logRequestInfo req

  (req', bodyContent) <- captureRequestBody req

  logBodyContent bodyContent
  hFlush stdout

  app req' <| \res -> do
    logSection "RESPONSE" time
    logResponseInfo res
    hFlush stdout

    sendResponse res

logSection :: String -> UTCTime -> IO ()
logSection name time = putStrLn <| "\n[" <> name <> "] " <> show time

logRequestInfo :: Request -> IO ()
logRequestInfo req = do
  let logLine prefix value = putStrLn <| "  " <> prefix <> ": " <> value
  logLine "Method" <| unpack (requestMethod req)
  logLine "Path" <| "/" <> showPath (pathInfo req)
  logLine "Headers" <| show (requestHeaders req)
  logLine "Query Parameters" <| unpack (Wai.rawQueryString req)
  where
    showPath :: [Text] -> String
    showPath [] = ""
    showPath xs = unwords (map T.unpack xs)

logResponseInfo :: Response -> IO ()
logResponseInfo res = do
  let logLine prefix value = putStrLn <| "  " <> prefix <> ": " <> value
  logLine "Status" <| show <| statusCode <| responseStatus res
  logLine "Headers" <| show <| responseHeaders res

logBodyContent :: ByteString -> IO ()
logBodyContent body = do
  logLine "Body Length" <| show (BS.length body) <> " bytes"
  logDecodedBody body
  where
    logLine prefix value = putStrLn <| "  " <> prefix <> ": " <> value
    logDecodedBody content
      | BS.null content = logLine "Body" "<empty>"
      | otherwise = do
          result <- try (pure $! TE.decodeUtf8 content) :: IO (Either SomeException Text)
          case result of
            Right text -> logLine "Body" <| T.unpack text
            Left _ -> logLine "Body" "<binary data>"

captureRequestBody :: Request -> IO (Request, ByteString)
captureRequestBody req = do
  bodyChunks <- readRequestBodyChunks req

  let bodyContent = BS.concat bodyChunks

  bodyRef <- newIORef [bodyContent]

  let req' = setRequestBodyChunks (getBodyChunk bodyRef) req

  pure (req', bodyContent)

readRequestBodyChunks :: Request -> IO [ByteString]
readRequestBodyChunks = go []
  where
    go :: [ByteString] -> Request -> IO [ByteString]
    go acc req = do
      chunk <- getRequestBodyChunk req
      case BS.null chunk of
        True -> pure (reverse acc)
        False -> go (chunk : acc) req

getBodyChunk :: IORef [ByteString] -> IO ByteString
getBodyChunk ref = do
  chunks <- readIORef ref
  case chunks of
    [] -> pure BS.empty
    (x : xs) -> do
      modifyIORef' ref (const xs)
      pure x
