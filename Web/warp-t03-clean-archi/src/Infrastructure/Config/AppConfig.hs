module Infrastructure.Config.AppConfig
  ( AppConfig (..)
  , defaultConfig
  ) where

data AppConfig = AppConfig
  { port :: Int
  ,
    dbPath :: FilePath
  }

defaultConfig :: AppConfig
defaultConfig =
  AppConfig
    { port = 8000
    , dbPath = "users.db"
    }
