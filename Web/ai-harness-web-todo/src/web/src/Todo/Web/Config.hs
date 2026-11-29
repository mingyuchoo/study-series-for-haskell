{-# LANGUAGE DerivingStrategies #-}

module Todo.Web.Config
  ( WebConfig (..)
  , defaultDatabasePath
  , defaultPort
  , resolveConfig
  ) where

import Data.Maybe (fromMaybe)
import Text.Read (readMaybe)

data WebConfig = WebConfig
  { webPort         :: Int
  , webDatabasePath :: FilePath
  }
  deriving stock (Eq, Show)

defaultPort :: Int
defaultPort = 8081

defaultDatabasePath :: FilePath
defaultDatabasePath = "todo.db"

resolveConfig :: Maybe String -> Maybe String -> WebConfig
resolveConfig rawDatabasePath rawPort =
  WebConfig
    { webPort = fromMaybe defaultPort (rawPort >>= readMaybe)
    , webDatabasePath = fromMaybe defaultDatabasePath rawDatabasePath
    }
