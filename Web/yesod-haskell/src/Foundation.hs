{-# LANGUAGE InstanceSigs #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE ViewPatterns #-}

module Foundation
where

import Database.Persist.Sql (ConnectionPool, SqlBackend, SqlPersistT, runSqlPool)
import Model
import Settings
import Text.Hamlet (hamletFile)
import Text.Lucius (luciusFile)
import Yesod.Core
import Yesod.Form (FormMessage, defaultFormMessage)
import Yesod.Persist

data App = App
  { appSettings :: AppSettings
  , appConnectionPool :: ConnectionPool
  }

mkYesodData "App" $(parseRoutesFile "config/routes.yesodroutes")

instance Yesod App where
  defaultLayout :: WidgetFor App () -> HandlerFor App Html
  defaultLayout widget = do
    pc <- widgetToPageContent $ do
      toWidget $(luciusFile "templates/default-layout.lucius")
      widget
    muser <- lookupSession "userName"
    mmsg <- getMessage
    mroute <- getCurrentRoute
    withUrlRenderer $(hamletFile "templates/default-layout.hamlet")

  makeSessionBackend :: App -> IO (Maybe SessionBackend)
  makeSessionBackend _ =
    Just <$> defaultClientSessionBackend 120 "config/client_session_key.aes"

instance RenderMessage App FormMessage where
  renderMessage _ _ = defaultFormMessage

instance YesodPersist App where
  type YesodPersistBackend App = SqlBackend
  runDB :: SqlPersistT (HandlerFor App) a -> HandlerFor App a
  runDB action = do
    app <- getYesod
    runSqlPool action (appConnectionPool app)

maybeAuthId :: HandlerFor App (Maybe UserId)
maybeAuthId = do
  mUid <- lookupSession "userId"
  return $ mUid >>= fromPathPiece

requireAuthId :: HandlerFor App UserId
requireAuthId = do
  mUid <- maybeAuthId
  case mUid of
    Nothing -> redirect LoginR
    Just uid -> return uid

requireAuth :: HandlerFor App (Entity User)
requireAuth = do
  uid <- requireAuthId
  mUser <- runDB $ get uid
  case mUser of
    Nothing -> redirect LoginR
    Just user -> return (Entity uid user)
