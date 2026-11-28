{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeOperators #-}

module Lib
  (
    appRunner
  ) where


import Flow ((<|))

import Infrastructure.Repositories.Operations.DatabaseOperations (initializeDatabase)

import Lucid ()

import Network.Wai (Application)
import Network.Wai.Handler.Warp (run)

import Presentation.API.TodoAPI (TodoAPI, todoServer)
import Presentation.Middleware.LoggingMiddleware (loggingMiddleware)
import Presentation.Web.WebAPI (WebAPI, webServer)

import Servant (Proxy (..), Server, serve, type (:<|>) (..))
import Servant.HTML.Lucid ()


app :: Application
app = loggingMiddleware <| serve appAPI appServer

appRunner :: IO ()
appRunner = do
  putStrLn "Starting server on port 8000..."
  _ <- initializeDatabase
  run 8000 app


type AppAPI = TodoAPI :<|> WebAPI

appAPI :: Proxy AppAPI
appAPI = Proxy

appServer :: Server AppAPI
appServer = todoServer :<|> webServer
