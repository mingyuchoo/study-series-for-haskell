{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Connection
  ( initializeDatabase
  ) where

import Database.SQLite.Simple (Connection, execute_, open)

import Infrastructure.Config.AppConfig (AppConfig (..))

initializeDatabase :: AppConfig -> IO Connection
initializeDatabase cfg = do
  conn <- open (dbPath cfg)
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)"
  pure conn
