{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Footprint
  ( DatabaseFootprint (..)
  , measureFootprint
  , measureShardFootprints
  ) where

import Database.SQLite.Simple (Connection, Only (..), Query, query_)

import Infrastructure.Concurrent (mapConcurrently)
import Infrastructure.Database.Connection (DbHandle, withReadConnection)
import Infrastructure.Database.MarketShards
  ( MarketShard (..)
  , MarketShards
  , shardCount
  , shardList
  )

import System.Directory (doesFileExist, getFileSize)

data DatabaseFootprint = DatabaseFootprint
  { footprintFileBytes :: !Integer
  , footprintFreeBytes :: !Integer
  , footprintWalBytes :: !Integer
  }
  deriving stock (Eq, Show)

instance Semigroup DatabaseFootprint where
  left <> right =
    DatabaseFootprint
      { footprintFileBytes = footprintFileBytes left + footprintFileBytes right
      , footprintFreeBytes = footprintFreeBytes left + footprintFreeBytes right
      , footprintWalBytes = footprintWalBytes left + footprintWalBytes right
      }

instance Monoid DatabaseFootprint where
  mempty = DatabaseFootprint 0 0 0

measureFootprint :: DbHandle -> FilePath -> IO DatabaseFootprint
measureFootprint db path = do
  (pages, freePages, pageSize) <- withReadConnection db $ \conn ->
    (,,)
      <$> pragmaValue conn "PRAGMA page_count"
      <*> pragmaValue conn "PRAGMA freelist_count"
      <*> pragmaValue conn "PRAGMA page_size"
  walBytes <- fileSizeOrZero (path <> "-wal")
  pure
    DatabaseFootprint
      { footprintFileBytes = pages * pageSize
      , footprintFreeBytes = freePages * pageSize
      , footprintWalBytes = walBytes
      }

measureShardFootprints :: MarketShards -> IO DatabaseFootprint
measureShardFootprints shards
  | shardCount shards <= 1 =
      mconcat <$> traverse measureOne (shardList shards)
  | otherwise =
      mconcat <$> mapConcurrently measureOne (shardList shards)
  where
    measureOne shard = measureFootprint (shardDatabase shard) (shardPath shard)

pragmaValue :: Connection -> Query -> IO Integer
pragmaValue conn pragma = do
  rows <- query_ conn pragma
  case rows of
    [Only value] -> pure value
    _ -> fail ("unexpected result for " <> show pragma)

fileSizeOrZero :: FilePath -> IO Integer
fileSizeOrZero path = do
  exists <- doesFileExist path
  case exists of
    True -> getFileSize path
    False -> pure 0
