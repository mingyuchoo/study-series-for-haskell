{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeOperators #-}

module Presentation.Web.WebAPI
  (
    WebAPI

  , webServer
  ) where


import Control.Monad.IO.Class (liftIO)

import Domain.Repositories.TodoRepository (getAllTodos)

import Flow ((<|))

import Infrastructure.Repositories.SQLiteTodoRepository (SQLiteRepo (..))

import Lucid (Html)

import Network.Wai.Application.Static (defaultWebAppSettings)

import Presentation.Web.Templates (indexTemplate)

import Servant (Get, Handler, Raw, Server, serveDirectoryWith, (:<|>) (..), (:>))
import Servant.HTML.Lucid (HTML)


type WebAPI = Get '[HTML] (Html ()) :<|> "static" :> Raw

webServer :: Server WebAPI
webServer = indexHandler :<|> staticFiles
  where
    indexHandler :: Handler (Html ())
    indexHandler = do
      todos <- liftIO <| runSQLiteRepo getAllTodos
      pure <| indexTemplate todos

    staticFiles :: Server Raw
    staticFiles = serveDirectoryWith (defaultWebAppSettings "static")
