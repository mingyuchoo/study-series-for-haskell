{-# LANGUAGE OverloadedStrings #-}

module Lib
  ( appRunner
  , withUserApplication
  ) where

import Adapters.Repository.AuthRepositoryAdapter (mkAuthRepositoryPort)
import Adapters.Repository.OrderRepositoryAdapter (mkOrderRepositoryPort)
import Adapters.Repository.UserRepositoryAdapter (mkUserRepositoryPort)
import Adapters.Web.AppRouter (AppDeps (..), app)

import Application.AuthService (mkAuthService)
import Application.OrderService (mkOrderService)
import Application.UserService (mkUserService)

import Control.Exception (bracket)

import Data.Text qualified as T
import Data.Time.Clock (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUIDv4

import Flow ((<|))

import Infrastructure.Config.AppConfig (AppConfig (..), defaultConfig, loadConfig)
import Infrastructure.Database.Connection (closeDatabase, initializeDatabase)
import Infrastructure.Market.SessionEngine (createSessionRegistry)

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
  bracket (initializeDatabase config) closeDatabase $ \db -> do
    sessionRegistry <- createSessionRegistry
    let nextToken = UUID.toText <$> UUIDv4.nextRandom
        nowIso = T.pack . iso8601Show <$> getCurrentTime
        deps =
          AppDeps
            { depsAssetsDir = frontendAssetsDir config
            , depsUserService = mkUserService (mkUserRepositoryPort db)
            , depsAuthService = mkAuthService (mkAuthRepositoryPort db) nextToken nowIso
            , depsOrderService = mkOrderService (mkOrderRepositoryPort db) nowIso
            , depsSessionRegistry = sessionRegistry
            }
    useApplication (app deps)
