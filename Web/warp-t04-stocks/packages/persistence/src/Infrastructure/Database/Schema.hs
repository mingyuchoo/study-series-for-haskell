{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Schema
  ( createMainSchema
  , createShardSchema
  , legacyMarketTablesExist
  , perMarketTables
  , sharedMarketTables
  ) where

import Data.Foldable (traverse_)
import Data.Text qualified as T

import Database.SQLite.Simple (Connection, Only (..), Query, execute_, query_)

createMainSchema :: Connection -> IO ()
createMainSchema conn = traverse_ (execute_ conn) (accountStatements <> registryStatements)

createShardSchema :: Connection -> IO ()
createShardSchema conn = traverse_ (execute_ conn) marketStatements

legacyMarketTablesExist :: Connection -> IO Bool
legacyMarketTablesExist conn = do
  rows <-
    query_
      conn
      "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'market_state'"
  pure (rows /= [Only (0 :: Int)])

sharedMarketTables :: [T.Text]
sharedMarketTables = ["stocks"]

perMarketTables :: [T.Text]
perMarketTables =
  [ "market_state"
  , "market_sessions"
  , "quotes"
  , "candles_minute"
  , "candles_daily"
  , "trades"
  , "order_book_snapshots"
  , "trade_flows"
  , "market_pulses"
  , "sector_means"
  ]

accountStatements :: [Query]
accountStatements =
  [ "CREATE TABLE IF NOT EXISTS users (\
    \id INTEGER PRIMARY KEY AUTOINCREMENT, \
    \name TEXT NOT NULL)"
  , "CREATE TABLE IF NOT EXISTS user_credentials (\
    \user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE, \
    \email TEXT NOT NULL UNIQUE, \
    \password_salt TEXT NOT NULL, \
    \password_hash TEXT NOT NULL, \
    \created_at TEXT NOT NULL)"
  , "CREATE TABLE IF NOT EXISTS auth_sessions (\
    \token TEXT PRIMARY KEY, \
    \user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE, \
    \created_at TEXT NOT NULL)"
  , "CREATE TABLE IF NOT EXISTS orders (\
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
  , "CREATE INDEX IF NOT EXISTS idx_orders_user_id_id ON orders (user_id, id DESC)"
  , "CREATE INDEX IF NOT EXISTS idx_auth_sessions_user_id ON auth_sessions (user_id)"
  ]

registryStatements :: [Query]
registryStatements =
  [ "CREATE TABLE IF NOT EXISTS markets (\
    \id INTEGER PRIMARY KEY AUTOINCREMENT, \
    \owner_user_id INTEGER UNIQUE REFERENCES users(id) ON DELETE CASCADE, \
    \is_guest INTEGER NOT NULL DEFAULT 0 CHECK (is_guest IN (0, 1)), \
    \created_at TEXT NOT NULL, \
    \CHECK ((owner_user_id IS NULL) = (is_guest = 1)))"
  , "CREATE UNIQUE INDEX IF NOT EXISTS idx_markets_single_guest ON markets (is_guest) WHERE is_guest = 1"
  , "CREATE TABLE IF NOT EXISTS market_layout (\
    \id INTEGER PRIMARY KEY CHECK (id = 1), \
    \shard_count INTEGER NOT NULL CHECK (shard_count > 0))"
  ]

marketStatements :: [Query]
marketStatements =
  [ "CREATE TABLE IF NOT EXISTS stocks (\
    \code TEXT PRIMARY KEY, \
    \name TEXT NOT NULL, \
    \sector TEXT NOT NULL, \
    \tick_size REAL NOT NULL, \
    \sigma REAL NOT NULL, \
    \display_order INTEGER NOT NULL)"
  , "CREATE TABLE IF NOT EXISTS market_state (\
    \market_id INTEGER PRIMARY KEY, \
    \session_no INTEGER NOT NULL, \
    \clock INTEGER NOT NULL, \
    \ticks INTEGER NOT NULL, \
    \pulse INTEGER NOT NULL, \
    \composite REAL NOT NULL, \
    \last_mean REAL NOT NULL, \
    \breadth_up INTEGER NOT NULL, \
    \breadth_down INTEGER NOT NULL, \
    \breadth_flat INTEGER NOT NULL, \
    \sectors TEXT NOT NULL, \
    \others TEXT NOT NULL, \
    \trade_id INTEGER NOT NULL, \
    \rng_state INTEGER NOT NULL, \
    \updates_in_second INTEGER NOT NULL, \
    \running INTEGER NOT NULL, \
    \updated_at TEXT NOT NULL)"
  , "CREATE TABLE IF NOT EXISTS market_sessions (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \session_no INTEGER NOT NULL, \
    \opened_at TEXT NOT NULL, \
    \closed_at TEXT, \
    \PRIMARY KEY (market_id, session_no)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS quotes (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \anchor REAL NOT NULL, \
    \last REAL NOT NULL, \
    \open REAL NOT NULL, \
    \high REAL NOT NULL, \
    \low REAL NOT NULL, \
    \prev_close REAL NOT NULL, \
    \volume INTEGER NOT NULL, \
    \turnover REAL NOT NULL, \
    \dir INTEGER NOT NULL, \
    \changed_at INTEGER NOT NULL, \
    \ticks INTEGER NOT NULL, \
    \PRIMARY KEY (market_id, stock_code)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS candles_minute (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \session_no INTEGER NOT NULL, \
    \t INTEGER NOT NULL, \
    \o REAL NOT NULL, h REAL NOT NULL, l REAL NOT NULL, c REAL NOT NULL, \
    \v INTEGER NOT NULL, a REAL NOT NULL, \
    \PRIMARY KEY (market_id, stock_code, session_no, t)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS candles_daily (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \day_index INTEGER NOT NULL, \
    \o REAL NOT NULL, h REAL NOT NULL, l REAL NOT NULL, c REAL NOT NULL, \
    \v INTEGER NOT NULL, a REAL NOT NULL, \
    \PRIMARY KEY (market_id, stock_code, day_index)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS trades (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \id INTEGER NOT NULL, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \session_no INTEGER NOT NULL, \
    \t INTEGER NOT NULL, \
    \price REAL NOT NULL, \
    \size INTEGER NOT NULL, \
    \side INTEGER NOT NULL, \
    \PRIMARY KEY (market_id, id)) WITHOUT ROWID"
  , "CREATE INDEX IF NOT EXISTS idx_trades_market_code_id ON trades (market_id, stock_code, id DESC)"
  , "CREATE TABLE IF NOT EXISTS order_book_snapshots (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \ticks INTEGER NOT NULL, \
    \bids TEXT NOT NULL, \
    \asks TEXT NOT NULL, \
    \PRIMARY KEY (market_id, stock_code)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS trade_flows (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \stock_code TEXT NOT NULL REFERENCES stocks(code), \
    \buy_small INTEGER NOT NULL, buy_medium INTEGER NOT NULL, \
    \buy_large INTEGER NOT NULL, buy_block INTEGER NOT NULL, \
    \sell_small INTEGER NOT NULL, sell_medium INTEGER NOT NULL, \
    \sell_large INTEGER NOT NULL, sell_block INTEGER NOT NULL, \
    \PRIMARY KEY (market_id, stock_code)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS market_pulses (\
    \market_id INTEGER NOT NULL REFERENCES market_state(market_id) ON DELETE CASCADE, \
    \session_no INTEGER NOT NULL, \
    \pulse INTEGER NOT NULL, \
    \clock INTEGER NOT NULL, \
    \composite REAL NOT NULL, \
    \breadth_up INTEGER NOT NULL, breadth_down INTEGER NOT NULL, breadth_flat INTEGER NOT NULL, \
    \updates_per_sec INTEGER NOT NULL, \
    \PRIMARY KEY (market_id, session_no, pulse)) WITHOUT ROWID"
  , "CREATE TABLE IF NOT EXISTS sector_means (\
    \market_id INTEGER NOT NULL, \
    \session_no INTEGER NOT NULL, \
    \pulse INTEGER NOT NULL, \
    \sector TEXT NOT NULL, \
    \change REAL NOT NULL, \
    \PRIMARY KEY (market_id, session_no, pulse, sector), \
    \FOREIGN KEY (market_id, session_no, pulse) \
    \REFERENCES market_pulses(market_id, session_no, pulse) ON DELETE CASCADE) WITHOUT ROWID"
  ]
