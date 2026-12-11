module Infrastructure.Config.AppConfig
  ( AppConfig (..)
  , defaultConfig
  , loadConfig
  ) where

import Data.Maybe (fromMaybe)
import System.Environment (lookupEnv)

data AppConfig = AppConfig
  { port :: Int
  , dbPath :: FilePath
  , frontendAssetsDir :: FilePath
  }

defaultConfig :: AppConfig
defaultConfig =
  AppConfig
    { port = 8000
    , dbPath = "users.db"
    , frontendAssetsDir = "apps/frontend/www"
    }

loadConfig :: IO AppConfig
loadConfig = do
  assetsDir <- lookupEnv "FRONTEND_ASSETS_DIR"
  pure
    defaultConfig {frontendAssetsDir = fromMaybe (frontendAssetsDir defaultConfig) assetsDir}
