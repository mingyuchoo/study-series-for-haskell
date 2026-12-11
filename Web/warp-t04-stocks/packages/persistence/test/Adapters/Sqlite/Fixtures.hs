{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.Fixtures
  ( TestStore (..)
  , fixedClock
  , insertUser
  , testShardCount
  , withArchive
  , withDatabase
  , withMarketConnection
  , withStore
  ) where

import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive)

import Control.Exception (bracket)

import Data.Text qualified as T

import Database.SQLite.Simple (Connection, Only (..), execute, lastInsertRowId)

import Domain.Market.Types (MarketId (..))
import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , closeDatabase
  , initializeDatabase
  , withWriteConnection
  )
import Infrastructure.Database.MarketShards
  ( MarketShards
  , ShardSettings (..)
  , closeMarketShards
  , openMarketShards
  , withShardWriteConnection
  )
import Infrastructure.Database.ShardedWriter (withShardedWriter)

data TestStore = TestStore
  { storeMain :: DbHandle
  , storeShards :: MarketShards
  }

fixedClock :: Clock
fixedClock = Clock (pure "2026-12-12T00:00:00Z")

testShardCount :: Int
testShardCount = 2

withDatabase :: (DbHandle -> IO a) -> IO a
withDatabase =
  bracket (initializeDatabase (DatabaseSettings ":memory:" 1)) closeDatabase

withStore :: (TestStore -> IO a) -> IO a
withStore action =
  withDatabase $ \db ->
    bracket
      (openMarketShards db (ShardSettings ":memory:" testShardCount 1))
      closeMarketShards
      (action . TestStore db)

withArchive :: (TestStore -> MarketArchive -> IO a) -> IO a
withArchive action =
  withStore $ \store ->
    withShardedWriter (storeShards store) 64 $ \writers ->
      action
        store
        (sqliteMarketArchive (storeMain store) (storeShards store) writers fixedClock)

withMarketConnection :: TestStore -> MarketId -> (Connection -> IO a) -> IO a
withMarketConnection store (MarketId key) = withShardWriteConnection (storeShards store) key

insertUser :: TestStore -> T.Text -> IO UserId
insertUser store name =
  withWriteConnection (storeMain store) $ \conn -> do
    execute conn "INSERT INTO users (name) VALUES (?)" (Only name)
    UserId . fromIntegral <$> lastInsertRowId conn
