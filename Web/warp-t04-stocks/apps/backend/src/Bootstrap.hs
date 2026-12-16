module Bootstrap
  ( runServer
  , withApplication
  ) where

import Adapters.Security.Pbkdf2Hasher (pbkdf2Hasher)
import Adapters.Security.UuidTokenIssuer (uuidTokenIssuer)
import Adapters.Sqlite.IdentityStore (sqliteAccountRegistry, sqliteSessionRegistry)
import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)
import Adapters.Sqlite.MarketReader (sqliteMarketReader)
import Adapters.Sqlite.OrderLedger (sqliteOrderLedger)
import Adapters.Sqlite.UserDirectory (sqliteUserDirectory)
import Adapters.Web.AppRouter (AppDeps (..), app)

import Application.Identity.Authentication (AuthenticationRoles (..), mkAuthService)
import Application.Identity.UserManagement (mkUserService)
import Application.Market.Access (MarketAccessRoles (..), mkMarketAccessService)
import Application.Market.Control (mkMarketControlService)
import Application.Market.Query (mkMarketQueryService)
import Application.Market.Roles (MarketArchive)
import Application.Market.Simulation (SimulationRoles (..), mkMarketSimulationService)
import Application.Trading.OrderDesk (OrderDeskRoles (..), mkOrderService)

import Bootstrap.Config
  ( AppConfig (..)
  , databaseSettingsFor
  , defaultConfig
  , loadConfig
  , shardSettingsFor
  )
import Bootstrap.StatsReporter (RuntimeStats (..), withStatsReporter)
import Bootstrap.System (mkCachedClock, randomSeeds, systemClock)

import Control.Exception (bracket)

import Data.Function ((&))

import Infrastructure.Database.Connection (DbHandle, closeDatabase, initializeDatabase)
import Infrastructure.Database.Footprint (measureFootprint, measureShardFootprints)
import Infrastructure.Database.MarketShards
  ( MarketShards
  , closeMarketShards
  , openMarketShards
  )
import Infrastructure.Database.ShardedWriter (withShardedWriter)
import Infrastructure.Market.MarketBroadcast (marketFeedFor, newMarketBroadcast)
import Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , marketRuntimeFor
  , withMarketSupervisor
  )
import Infrastructure.Market.MarketViewing (marketViewingFor)

import Network.Wai (Application)
import Network.Wai.Handler.Warp
  ( Settings
  , defaultSettings
  , runSettings
  , setFdCacheDuration
  , setFileInfoCacheDuration
  , setPort
  )

import Numeric.Natural (Natural)

runServer :: IO ()
runServer = do
  config <- loadConfig
  putStrLn ("listening on " <> show (port config))
  withConfiguredApplication config (runSettings (serverSettings config))

serverSettings :: AppConfig -> Settings
serverSettings config =
  defaultSettings
    & setPort (port config)
    & setFdCacheDuration 10
    & setFileInfoCacheDuration 10

withApplication :: FilePath -> (Application -> IO a) -> IO a
withApplication databasePath =
  withConfiguredApplication defaultConfig {dbPath = databasePath}

withConfiguredApplication :: AppConfig -> (Application -> IO a) -> IO a
withConfiguredApplication config useApplication = do
  cachedClock <- mkCachedClock
  bracket (initializeDatabase (databaseSettingsFor config)) closeDatabase $ \db ->
    bracket (openMarketShards db (shardSettingsFor config)) closeMarketShards $ \shards ->
      withShardedWriter shards writerQueueCapacity $ \writers ->
        withMarketRuntime
          config
          db
          shards
          (sqliteMarketArchive db shards writers cachedClock)
          useApplication

withMarketRuntime
  :: AppConfig
  -> DbHandle
  -> MarketShards
  -> MarketArchive
  -> (Application -> IO a)
  -> IO a
withMarketRuntime config db shards archive useApplication = do
  broadcast <- newMarketBroadcast subscriberQueueCapacity
  let simulation =
        mkMarketSimulationService
          SimulationRoles
            { simulationArchive = archive
            , simulationFeed = marketFeedFor broadcast
            }
  withMarketSupervisor (supervisorSettingsFor config) simulation broadcast $ \supervisor -> do
    let deps =
          AppDeps
            { depsAssetsDir = frontendAssetsDir config
            , depsUserService = mkUserService (sqliteUserDirectory db shards)
            , depsAuthService = mkAuthService (authenticationRoles db)
            , depsOrderService =
                mkOrderService
                  OrderDeskRoles
                    { orderLedger = sqliteOrderLedger db
                    , orderClock = systemClock
                    }
            , depsMarketAccess =
                mkMarketAccessService
                  MarketAccessRoles {accessArchive = archive, accessSeeds = randomSeeds}
            , depsMarketControl = mkMarketControlService (marketRuntimeFor supervisor)
            , depsMarketQuery = mkMarketQueryService (sqliteMarketReader shards)
            , depsMarketViewing = marketViewingFor supervisor broadcast
            }
    withStatsReporter (statsIntervalSeconds config) (runtimeStats db shards config supervisor) $
      useApplication (app deps)

authenticationRoles :: DbHandle -> AuthenticationRoles
authenticationRoles db =
  AuthenticationRoles
    { accountRegistry = sqliteAccountRegistry db
    , sessionRegistry = sqliteSessionRegistry db
    , passwordHasher = pbkdf2Hasher
    , tokenIssuer = uuidTokenIssuer
    , authClock = systemClock
    }

runtimeStats
  :: DbHandle -> MarketShards -> AppConfig -> MarketSupervisor -> IO RuntimeStats
runtimeStats db shards config supervisor =
  RuntimeStats
    <$> ((<>) <$> measureFootprint db (dbPath config) <*> measureShardFootprints shards)
    <*> activeMarketCount supervisor

supervisorSettingsFor :: AppConfig -> SupervisorSettings
supervisorSettingsFor config =
  SupervisorSettings
    { settingsAutorun = marketAutorun config
    , settingsIdleGraceMicros = marketIdleGraceSeconds config * 1000000
    , settingsTickIntervalMs = marketTickMs config
    , settingsBatchTicks = marketBatchTicks config
    }

writerQueueCapacity :: Natural
writerQueueCapacity = 256

subscriberQueueCapacity :: Natural
subscriberQueueCapacity = 200
