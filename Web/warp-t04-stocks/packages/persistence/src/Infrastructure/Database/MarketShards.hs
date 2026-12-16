{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.MarketShards
  ( MarketShard (..)
  , MarketShards
  , ShardSettings (..)
  , closeMarketShards
  , openMarketShards
  , shardCount
  , shardForKey
  , shardList
  , withShardWriteConnection
  ) where

import Control.Exception (bracket_, onException)

import Data.Foldable (traverse_)
import Data.Set qualified as Set
import Data.Vector qualified as V

import Database.SQLite.Simple
  ( Connection
  , Only (..)
  , Query (..)
  , execute
  , execute_
  , query_
  , withTransaction
  )

import Infrastructure.Concurrent (mapConcurrentlyBounded)
import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , closeDatabase
  , initializeShardDatabase
  , isInMemory
  , withReadConnection
  , withWriteConnection
  )
import Infrastructure.Database.Schema
  ( legacyMarketTablesExist
  , perMarketTables
  , sharedMarketTables
  )

import System.FilePath (dropExtension, takeExtension)

data ShardSettings = ShardSettings
  { shardMainPath :: !FilePath
  , shardRequestedCount :: !Int
  , shardReaderCount :: !Int
  }
  deriving stock (Eq, Show)

data MarketShard = MarketShard
  { shardIndex :: !Int
  , shardPath :: !FilePath
  , shardDatabase :: !DbHandle
  }

newtype MarketShards = MarketShards (V.Vector MarketShard)

openMarketShards :: DbHandle -> ShardSettings -> IO MarketShards
openMarketShards mainDb settings = do
  count <- resolveShardCount mainDb (shardRequestedCount settings)
  shards <- openAll count
  let opened = MarketShards (V.fromList shards)
  prepareShards mainDb settings opened `onException` closeMarketShards opened
  pure opened
  where
    openAll count = go [] [0 .. count - 1]
    go opened [] = pure (reverse opened)
    go opened (index : rest) = do
      shard <-
        openShard settings index `onException` traverse_ (closeDatabase . shardDatabase) opened
      go (shard : opened) rest

prepareShards :: DbHandle -> ShardSettings -> MarketShards -> IO ()
prepareShards mainDb settings shards = do
  migrateLegacyMarkets mainDb (shardMainPath settings) shards
  sweepOrphanMarkets mainDb shards

openShard :: ShardSettings -> Int -> IO MarketShard
openShard settings index = do
  let path = shardPathFor (shardMainPath settings) index
  db <-
    initializeShardDatabase
      DatabaseSettings {databasePath = path, databaseReaderCount = shardReaderCount settings}
  pure MarketShard {shardIndex = index, shardPath = path, shardDatabase = db}

shardPathFor :: FilePath -> Int -> FilePath
shardPathFor mainPath index
  | isInMemory mainPath = mainPath
  | otherwise = dropExtension mainPath <> ".market-" <> show index <> takeExtension mainPath

closeMarketShards :: MarketShards -> IO ()
closeMarketShards = traverse_ (closeDatabase . shardDatabase) . shardList

shardList :: MarketShards -> [MarketShard]
shardList (MarketShards shards) = V.toList shards

shardCount :: MarketShards -> Int
shardCount (MarketShards shards) = V.length shards

shardForKey :: MarketShards -> Int -> MarketShard
shardForKey (MarketShards shards) key = shards V.! (key `mod` V.length shards)

withShardWriteConnection :: MarketShards -> Int -> (Connection -> IO a) -> IO a
withShardWriteConnection shards key = withWriteConnection (shardDatabase (shardForKey shards key))

resolveShardCount :: DbHandle -> Int -> IO Int
resolveShardCount mainDb requested =
  withWriteConnection mainDb $ \conn -> withTransaction conn $ do
    execute
      conn
      "INSERT OR IGNORE INTO market_layout (id, shard_count) VALUES (1, ?)"
      (Only (max 1 requested))
    rows <- query_ conn "SELECT shard_count FROM market_layout WHERE id = 1"
    case rows of
      [Only count] -> pure count
      _ -> fail "market_layout has no shard count"

migrateLegacyMarkets :: DbHandle -> FilePath -> MarketShards -> IO ()
migrateLegacyMarkets mainDb mainPath shards = do
  legacy <- withReadConnection mainDb legacyMarketTablesExist
  case legacy && not (isInMemory mainPath) of
    False -> pure ()
    True -> do
      traverse_ (copyLegacyInto mainPath (shardCount shards)) (shardList shards)
      withWriteConnection mainDb $ \conn ->
        withTransaction conn (traverse_ (dropTable conn) legacyDropOrder)
  where
    legacyDropOrder = reverse perMarketTables <> sharedMarketTables
    dropTable conn table = execute_ conn (Query ("DROP TABLE IF EXISTS " <> table))

copyLegacyInto :: FilePath -> Int -> MarketShard -> IO ()
copyLegacyInto mainPath count shard =
  withWriteConnection (shardDatabase shard) $ \conn ->
    bracket_
      (execute conn "ATTACH DATABASE ? AS legacy" (Only mainPath))
      (execute_ conn "DETACH DATABASE legacy")
      ( withTransaction conn $ do
          traverse_ (copyShared conn) sharedMarketTables
          traverse_ (copyPerMarket conn) perMarketTables
      )
  where
    copyShared conn table =
      execute_
        conn
        (Query ("INSERT OR IGNORE INTO " <> table <> " SELECT * FROM legacy." <> table))
    copyPerMarket conn table =
      execute
        conn
        ( Query
            ( "INSERT OR IGNORE INTO "
                <> table
                <> " SELECT * FROM legacy."
                <> table
                <> " WHERE market_id % ? = ?"
            )
        )
        (count, shardIndex shard)

sweepOrphanMarkets :: DbHandle -> MarketShards -> IO ()
sweepOrphanMarkets mainDb shards = do
  registered <-
    Set.fromList . map fromOnly
      <$> withReadConnection mainDb (`query_` "SELECT id FROM markets")
  _ <-
    mapConcurrentlyBounded
      (max 1 (shardCount shards))
      (sweepShard registered)
      (shardList shards)
  pure ()
  where
    sweepShard :: Set.Set Int -> MarketShard -> IO ()
    sweepShard registered shard =
      withWriteConnection (shardDatabase shard) $ \conn -> withTransaction conn $ do
        stored <- map fromOnly <$> query_ conn "SELECT market_id FROM market_state"
        traverse_
          (execute conn "DELETE FROM market_state WHERE market_id = ?" . Only)
          (filter (`Set.notMember` registered) stored)
