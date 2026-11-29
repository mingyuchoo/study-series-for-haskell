{-# LANGUAGE OverloadedStrings #-}

module TestFoundation
  where

import Application ()
import Foundation (App (..))
import Model (migrateAll)
import Settings (defaultSettings)

import Control.Monad.IO.Class (liftIO)
import Control.Monad.Logger (runNoLoggingT)
import Database.Persist.Sql (SqlPersistT, runSqlPool)
import Database.Persist.Sqlite (createSqlitePool, runMigration)
import Test.Hspec (Spec, SpecWith, before)
import Yesod.Test (TestApp, YesodExample, getTestYesod)

makeTestFoundation :: IO App
makeTestFoundation = do
  pool <- runNoLoggingT $ createSqlitePool ":memory:" 1
  runNoLoggingT $ runSqlPool (runMigration migrateAll) pool
  return
    App
      { appSettings = defaultSettings
      , appConnectionPool = pool
      }

makeTestApp :: IO (TestApp App)
makeTestApp = do
  foundation <- makeTestFoundation
  return (foundation, id)

withApp :: SpecWith (TestApp App) -> Spec
withApp = before makeTestApp

runTestDB :: SqlPersistT IO a -> YesodExample App a
runTestDB action = do
  app <- getTestYesod
  liftIO $ runSqlPool action (appConnectionPool app)
