{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE ViewPatterns #-}
{-# OPTIONS_GHC -Wno-orphans #-}

module Application
where

import Foundation
import Model (migrateAll)
import Settings

import Control.Monad.Logger (runStderrLoggingT)
import Database.Persist.Sqlite (createSqlitePool, runMigration, runSqlPool)
import Network.Wai.Handler.Warp (run)
import Yesod.Core


import Handler.ApiComment
import Handler.ApiPost
import Handler.Auth
import Handler.Comment
import Handler.Home
import Handler.Post

mkYesodDispatch "App" resourcesApp

appMain :: IO ()
appMain = do
  let settings = defaultSettings
  pool <-
    runStderrLoggingT $
      createSqlitePool (appDatabasePath settings) 10
  runStderrLoggingT $ runSqlPool (runMigration migrateAll) pool
  let app =
        App
          { appSettings = settings
          , appConnectionPool = pool
          }
  putStrLn $ "서버가 포트 " ++ show (appPort settings) ++ "에서 실행 중입니다..."
  waiApp <- toWaiApp app
  run (appPort settings) waiApp
