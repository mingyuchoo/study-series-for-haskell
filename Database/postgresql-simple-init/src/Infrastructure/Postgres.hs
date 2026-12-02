module Infrastructure.Postgres
  ( loadConnectInfoFromEnv
  , withConnection
  ) where

import Control.Exception (bracket)

import Data.Maybe (fromMaybe)

import Database.PostgreSQL.Simple

import System.Environment (lookupEnv)

import Text.Read (readMaybe)

loadConnectInfoFromEnv :: IO ConnectInfo
loadConnectInfoFromEnv = do
  mHost <- lookupEnv "DB_HOST"
  mPort <- lookupEnv "DB_PORT"
  mName <- lookupEnv "DB_NAME"
  mUser <- lookupEnv "DB_USER"
  mPass <- lookupEnv "DB_PASSWORD"
  let port :: Int
      port = fromMaybe 5432 (mPort >>= readMaybe)
  pure
    defaultConnectInfo
      { connectHost = fromMaybe "127.0.0.1" mHost
      , connectPort = fromIntegral port
      , connectDatabase = fromMaybe "postgres" mName
      , connectUser = fromMaybe "postgres" mUser
      , connectPassword = fromMaybe "postgres" mPass
      }

withConnection :: ConnectInfo -> (Connection -> IO a) -> IO a
withConnection ci = bracket (connect ci) close
