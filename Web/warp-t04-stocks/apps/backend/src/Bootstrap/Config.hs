module Bootstrap.Config
  ( AppConfig (..)
  , databaseSettingsFor
  , defaultConfig
  , loadConfig
  , parseBool
  ) where

import Control.Concurrent (getNumCapabilities)

import Data.Char (toLower)
import Data.Maybe (fromMaybe)

import Infrastructure.Database.Connection (DatabaseSettings (..))

import System.Environment (lookupEnv)

import Text.Read (readMaybe)

data AppConfig = AppConfig
  { port :: Int
  , dbPath :: FilePath
  , dbReaderCount :: Int
  , frontendAssetsDir :: FilePath
  , marketAutorun :: Bool
  , marketIdleGraceSeconds :: Int
  , statsIntervalSeconds :: Int
  }
  deriving stock (Eq, Show)

defaultConfig :: AppConfig
defaultConfig =
  AppConfig
    { port = 8000
    , dbPath = "users.db"
    , dbReaderCount = 4
    , frontendAssetsDir = "apps/frontend/www"
    , marketAutorun = True
    , marketIdleGraceSeconds = 30
    , statsIntervalSeconds = 60
    }

loadConfig :: IO AppConfig
loadConfig = do
  assetsDir <- lookupEnv "FRONTEND_ASSETS_DIR"
  databasePath <- lookupEnv "DB_PATH"
  readerOverride <- (>>= readMaybe) <$> lookupEnv "DB_READER_COUNT"
  autorunOverride <- (>>= parseBool) <$> lookupEnv "MARKET_AUTORUN"
  graceOverride <- (>>= readMaybe) <$> lookupEnv "MARKET_IDLE_GRACE_SECONDS"
  statsOverride <- (>>= readMaybe) <$> lookupEnv "STATS_INTERVAL_SECONDS"
  capabilities <- getNumCapabilities
  pure
    defaultConfig
      { frontendAssetsDir = fromMaybe (frontendAssetsDir defaultConfig) assetsDir
      , dbPath = fromMaybe (dbPath defaultConfig) databasePath
      , dbReaderCount = fromMaybe capabilities readerOverride
      , marketAutorun = fromMaybe (marketAutorun defaultConfig) autorunOverride
      , marketIdleGraceSeconds =
          max 0 (fromMaybe (marketIdleGraceSeconds defaultConfig) graceOverride)
      , statsIntervalSeconds =
          max 0 (fromMaybe (statsIntervalSeconds defaultConfig) statsOverride)
      }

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
