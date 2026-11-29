{-# LANGUAGE OverloadedStrings #-}

module Settings
  where

import Data.Text (Text)

data AppSettings = AppSettings
  { appPort         :: Int
  , appDatabasePath :: Text
  }

defaultSettings :: AppSettings
defaultSettings =
  AppSettings
    { appPort = 3000
    , appDatabasePath = "blog.sqlite3"
    }
