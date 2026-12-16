module Bootstrap.Config
  ( AppConfig (..)
  , databaseSettingsFor
  , defaultConfig
  , defaultShardCount
  , loadConfig
  , parseBool
  , shardSettingsFor
  ) where

import Control.Concurrent (getNumCapabilities)

import Data.Char (toLower)
import Data.Maybe (fromMaybe)

import Infrastructure.Database.Connection (DatabaseSettings (..))
import Infrastructure.Database.MarketShards (ShardSettings (..))

import System.Environment (lookupEnv)

import Text.Read (readMaybe)

data AppConfig = AppConfig
  { port :: Int
  , dbPath :: FilePath
  , dbReaderCount :: Int
  , dbMarketShards :: Int
  , frontendAssetsDir :: FilePath
  , marketAutorun :: Bool
  , marketIdleGraceSeconds :: Int
  , marketTickMs :: Int
  , marketBatchTicks :: Int
  , statsIntervalSeconds :: Int
  }
  deriving stock (Eq, Show)

defaultConfig :: AppConfig
defaultConfig =
  AppConfig
    { port = 8000
    , dbPath = "users.db"
    , dbReaderCount = 4
    , dbMarketShards = 2
    , frontendAssetsDir = "apps/frontend/www"
    , marketAutorun = True
    , marketIdleGraceSeconds = 30
    , marketTickMs = 20
    , marketBatchTicks = 1
    , statsIntervalSeconds = 60
    }

loadConfig :: IO AppConfig
loadConfig = do
  assetsDir <- lookupEnv "FRONTEND_ASSETS_DIR"
  databasePath <- lookupEnv "DB_PATH"
  readerOverride <- (>>= readMaybe) <$> lookupEnv "DB_READER_COUNT"
  shardOverride <- (>>= readMaybe) <$> lookupEnv "DB_MARKET_SHARDS"
  autorunOverride <- (>>= parseBool) <$> lookupEnv "MARKET_AUTORUN"
  graceOverride <- (>>= readMaybe) <$> lookupEnv "MARKET_IDLE_GRACE_SECONDS"
  tickMsOverride <- (>>= readMaybe) <$> lookupEnv "MARKET_TICK_MS"
  batchTicksOverride <- (>>= readMaybe) <$> lookupEnv "MARKET_BATCH_TICKS"
  statsOverride <- (>>= readMaybe) <$> lookupEnv "STATS_INTERVAL_SECONDS"
  capabilities <- getNumCapabilities
  pure
    defaultConfig
      { frontendAssetsDir = fromMaybe (frontendAssetsDir defaultConfig) assetsDir
      , dbPath = fromMaybe (dbPath defaultConfig) databasePath
      , dbReaderCount = fromMaybe capabilities readerOverride
      , dbMarketShards = max 1 (fromMaybe (defaultShardCount capabilities) shardOverride)
      , marketAutorun = fromMaybe (marketAutorun defaultConfig) autorunOverride
      , marketIdleGraceSeconds =
          max 0 (fromMaybe (marketIdleGraceSeconds defaultConfig) graceOverride)
      , marketTickMs = max 1 (fromMaybe (marketTickMs defaultConfig) tickMsOverride)
      , marketBatchTicks = max 1 (fromMaybe (marketBatchTicks defaultConfig) batchTicksOverride)
      , statsIntervalSeconds =
          max 0 (fromMaybe (statsIntervalSeconds defaultConfig) statsOverride)
      }

defaultShardCount :: Int -> Int
defaultShardCount capabilities = max 1 (min 8 (capabilities `div` 3))

parseBool :: String -> Maybe Bool
parseBool raw =
  case map toLower raw of
    "true" -> Just True
    "1" -> Just True
    "false" -> Just False
    "0" -> Just False
    _ -> Nothing

databaseSettingsFor :: AppConfig -> DatabaseSettings
databaseSettingsFor config =
  DatabaseSettings
    { databasePath = dbPath config
    , databaseReaderCount = dbReaderCount config
    }

shardSettingsFor :: AppConfig -> ShardSettings
shardSettingsFor config =
  ShardSettings
    { shardMainPath = dbPath config
    , shardRequestedCount = dbMarketShards config
    , shardReaderCount =
        max
          4
          (min (dbReaderCount config) ((dbReaderCount config * 2) `div` dbMarketShards config))
    }
