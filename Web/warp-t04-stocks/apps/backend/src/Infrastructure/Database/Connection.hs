{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Connection
  ( DbHandle
  , closeDatabase
  , initializeDatabase
  , withConnection
  ) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)

import Database.SQLite.Simple (Connection, close, execute_, open)

import Infrastructure.Config.AppConfig (AppConfig (..))

newtype DbHandle = DbHandle (MVar Connection)

initializeDatabase :: AppConfig -> IO DbHandle
initializeDatabase cfg = do
  conn <- open (dbPath cfg)
  execute_ conn "PRAGMA foreign_keys = ON"
  execute_ conn "PRAGMA journal_mode = WAL"
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS users (\
    \id INTEGER PRIMARY KEY AUTOINCREMENT, \
    \name TEXT NOT NULL)"
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS user_credentials (\
    \user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE, \
    \email TEXT NOT NULL UNIQUE, \
    \password_salt TEXT NOT NULL, \
    \password_hash TEXT NOT NULL, \
    \created_at TEXT NOT NULL)"
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS auth_sessions (\
    \token TEXT PRIMARY KEY, \
    \user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE, \
    \created_at TEXT NOT NULL)"
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS orders (\
    \id INTEGER PRIMARY KEY AUTOINCREMENT, \
    \user_id INTEGER REFERENCES users(id) ON DELETE SET NULL, \
    \stock_code TEXT NOT NULL, \
    \side TEXT NOT NULL, \
    \limit_price REAL NOT NULL, \
    \quantity INTEGER NOT NULL, \
    \estimated_cost REAL NOT NULL, \
    \fee REAL NOT NULL, \
    \total_amount REAL NOT NULL, \
    \status TEXT NOT NULL, \
    \created_at TEXT NOT NULL)"
  DbHandle <$> newMVar conn

closeDatabase :: DbHandle -> IO ()
closeDatabase (DbHandle mvar) = withMVar mvar close

withConnection :: DbHandle -> (Connection -> IO a) -> IO a
withConnection (DbHandle mvar) = withMVar mvar
