{-# LANGUAGE OverloadedStrings #-}

module Lib
  ( appRunner
  , withUserApplication
  ) where

import Adapters.Web.UserWebAdapter (app)

import Application.UserService (mkUserService)

import Control.Exception (bracket)

import Database.SQLite.Simple (close)

import Flow ((<|))

import Infrastructure.Config.AppConfig (AppConfig (..), defaultConfig, loadConfig)
import Infrastructure.Database.Connection (initializeDatabase)

import Network.Wai (Application)
import Network.Wai.Handler.Warp (run)

appRunner :: IO ()
appRunner = do
  cfg <- loadConfig
  putStrLn <| "listening on " <> show (port cfg)
  withConfiguredApplication cfg (run (port cfg))

withUserApplication :: FilePath -> (Application -> IO a) -> IO a
withUserApplication databasePath =
  withConfiguredApplication defaultConfig {dbPath = databasePath}

withConfiguredApplication :: AppConfig -> (Application -> IO a) -> IO a
withConfiguredApplication config useApplication =
  bracket (initializeDatabase config) close $ \connection ->
    useApplication (app (frontendAssetsDir config) (mkUserService connection))
