{-# LANGUAGE OverloadedStrings #-}

module Todo.Api.Harness
  ( delete
  , get
  , jsonBody
  , patch
  , post
  , put
  , statusOf
  , withApi
  ) where

import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Network.HTTP.Types (Method, hContentType, statusCode)
import Network.Wai (Request (..), defaultRequest)
import Network.Wai.Test
  ( SRequest (..)
  , SResponse (..)
  , Session
  , request
  , runSession
  , setPath
  , srequest
  )
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Todo.Api.Server (application)
import Todo.Store.Sqlite (withStore)

withApi :: Session a -> IO a
withApi session =
  withSystemTempDirectory "api-test" $ \dir ->
    withStore (dir </> "todo.db") $ \conn ->
      runSession session (application conn)

buildRequest :: Method -> Text -> Request
buildRequest method path =
  setPath
    defaultRequest
      { requestMethod = method
      , requestHeaders = [(hContentType, "application/json")]
      }
    (TE.encodeUtf8 path)

get :: Text -> Session SResponse
get path = request (buildRequest "GET" path)

delete :: Text -> Session SResponse
delete path = request (buildRequest "DELETE" path)

post :: Text -> LBS.ByteString -> Session SResponse
post = withBody "POST"

patch :: Text -> LBS.ByteString -> Session SResponse
patch = withBody "PATCH"

put :: Text -> LBS.ByteString -> Session SResponse
put = withBody "PUT"

withBody :: Method -> Text -> LBS.ByteString -> Session SResponse
withBody method path body = srequest (SRequest (buildRequest method path) body)

jsonBody :: (Aeson.FromJSON a) => SResponse -> Maybe a
jsonBody = Aeson.decode . simpleBody

statusOf :: SResponse -> Int
statusOf = statusCode . simpleStatus
