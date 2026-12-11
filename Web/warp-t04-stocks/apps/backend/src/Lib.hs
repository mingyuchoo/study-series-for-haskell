{-# LANGUAGE OverloadedStrings #-}

module Lib
  ( appRunner
  , withUserApplication
  ) where

import Adapters.Repository.AuthRepositoryAdapter (mkAuthRepositoryPort)
import Adapters.Repository.MarketQueryAdapter (mkMarketQueryPort)
import Adapters.Repository.MarketRepositoryAdapter (mkMarketRepositoryPort)
import Adapters.Repository.OrderRepositoryAdapter (mkOrderRepositoryPort)
import Adapters.Repository.UserRepositoryAdapter (mkUserRepositoryPort)
import Adapters.Web.AppRouter (AppDeps (..), app)

import Application.AuthService (mkAuthService)
import Application.MarketAccessService (mkMarketAccessService)
import Application.MarketControlService (mkMarketControlService)
import Application.MarketQueryService (mkMarketQueryService)
import Application.MarketSimulationService (mkMarketSimulationService)
import Application.OrderService (mkOrderService)
import Application.UserService (mkUserService)

import Control.Exception (bracket)

import Data.Text qualified as T
import Data.Time.Clock (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUIDv4

import Flow ((<|), (|>))

import Infrastructure.Config.AppConfig (AppConfig (..), defaultConfig, loadConfig)
import Infrastructure.Database.Connection (DbHandle, closeDatabase, initializeDatabase)
import Infrastructure.Database.Footprint (measureFootprint)
import Infrastructure.Database.GroupCommitWriter (withGroupCommitWriter)
import Infrastructure.Market.MarketBroadcast (feedPortFor, newMarketBroadcast)
import Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , runtimePortFor
  , withMarketSupervisor
  )
import Infrastructure.Monitoring.StatsReporter (RuntimeStats (..), withStatsReporter)

import Network.Wai (Application)

import Numeric.Natural (Natural)

import Network.Wai.Handler.Warp
  ( Settings
  , defaultSettings
  , runSettings
  , setFdCacheDuration
  , setFileInfoCacheDuration
  , setPort
  )
import System.Random (randomIO)

appRunner :: IO ()
appRunner = do
  cfg <- loadConfig
  putStrLn <| "listening on " <> show (port cfg)
  withConfiguredApplication cfg (runSettings (serverSettings cfg))

serverSettings :: AppConfig -> Settings
serverSettings cfg =
  defaultSettings
    |> setPort (port cfg)
    |> setFdCacheDuration 10
    |> setFileInfoCacheDuration 10

withUserApplication :: FilePath -> (Application -> IO a) -> IO a
withUserApplication databasePath =
  withConfiguredApplication defaultConfig {dbPath = databasePath}

withConfiguredApplication :: AppConfig -> (Application -> IO a) -> IO a
withConfiguredApplication config useApplication =
  bracket (initializeDatabase config) closeDatabase $ \db ->
    withGroupCommitWriter db writerQueueCapacity $ \writer -> do
      broadcast <- newMarketBroadcast subscriberQueueCapacity
      let nextToken = UUID.toText <$> UUIDv4.nextRandom
          nowIso = T.pack . iso8601Show <$> getCurrentTime
          marketRepo = mkMarketRepositoryPort db writer nowIso
          simulation = mkMarketSimulationService marketRepo (feedPortFor broadcast)
      withMarketSupervisor (supervisorSettingsFor config) simulation broadcast $ \supervisor -> do
        let deps =
              AppDeps
                { depsAssetsDir = frontendAssetsDir config
                , depsUserService = mkUserService (mkUserRepositoryPort db)
                , depsAuthService = mkAuthService (mkAuthRepositoryPort db) nextToken nowIso
                , depsOrderService = mkOrderService (mkOrderRepositoryPort db) nowIso
                , depsMarketAccess = mkMarketAccessService marketRepo randomIO
                , depsMarketControl = mkMarketControlService (runtimePortFor supervisor)
                , depsMarketQuery = mkMarketQueryService (mkMarketQueryPort db)
                , depsMarketSupervisor = supervisor
                , depsMarketBroadcast = broadcast
                }
        withStatsReporter (statsIntervalSeconds config) (runtimeStats db config supervisor) $
          useApplication (app deps)

runtimeStats :: DbHandle -> AppConfig -> MarketSupervisor -> IO RuntimeStats
runtimeStats db config supervisor =
  RuntimeStats
    <$> measureFootprint db (dbPath config)
    <*> activeMarketCount supervisor

supervisorSettingsFor :: AppConfig -> SupervisorSettings
supervisorSettingsFor config =
  SupervisorSettings
    { settingsAutorun = marketAutorun config
    , settingsIdleGraceMicros = marketIdleGraceSeconds config * 1000000
    }

writerQueueCapacity :: Natural
writerQueueCapacity = 256

subscriberQueueCapacity :: Natural
subscriberQueueCapacity = 200
