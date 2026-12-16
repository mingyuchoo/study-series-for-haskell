{-# LANGUAGE OverloadedStrings #-}

module Main
  ( main
  ) where

import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)
import Adapters.Sqlite.MarketReader (sqliteMarketReader)

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive (..), MarketReader (..))

import Control.Concurrent (forkIO, getNumCapabilities, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (bracket, evaluate)
import Control.Monad (forM, forM_, replicateM_)

import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute)

import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Record (toStoredMarket, toWriteBatch)
import Domain.Market.Simulation (MarketState, initialMarket, stepMarket)
import Domain.Market.Types (MarketActivity (..), MarketId)
import Domain.SharedKernel (UserId (..))

import GHC.Clock (getMonotonicTime)

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , closeDatabase
  , initializeDatabase
  , withWriteConnection
  )
import Infrastructure.Database.Footprint (measureShardFootprints)
import Infrastructure.Database.MarketShards
  ( ShardSettings (..)
  , closeMarketShards
  , openMarketShards
  , shardCount
  )
import Infrastructure.Database.ShardedWriter (withShardedWriter)

import System.Directory
  ( createDirectoryIfMissing
  , getTemporaryDirectory
  , removePathForcibly
  )
import System.Environment (lookupEnv)
import System.FilePath ((</>))

import Text.Printf (printf)
import Text.Read (readMaybe)

data ReadBenchSettings = ReadBenchSettings
  { benchMarkets :: !Int
  , benchTicks :: !Int
  , benchShards :: !Int
  , benchReadersPerShard :: !Int
  , benchWorkers :: !Int
  , benchSeconds :: !Int
  }

main :: IO ()
main = do
  settings <- loadSettings
  capabilities <- getNumCapabilities
  directory <- (</> "stocks-reader-bench") <$> getTemporaryDirectory
  removePathForcibly directory
  createDirectoryIfMissing True directory
  let databasePath = directory </> "reader-bench.db"
      databaseSettings = DatabaseSettings databasePath capabilities
      shardSettings =
        ShardSettings databasePath (benchShards settings) (benchReadersPerShard settings)
  bracket (initializeDatabase databaseSettings) closeDatabase $ \db ->
    bracket (openMarketShards db shardSettings) closeMarketShards $ \shards ->
      withShardedWriter shards 256 $ \writers -> do
        let archive = sqliteMarketArchive db shards writers (Clock (pure "2026-12-12T00:00:00Z"))
            reader = sqliteMarketReader shards
        marketIds <- forM [1 .. benchMarkets settings] $ \n -> do
          userId <- withWriteConnection db $ \conn -> do
            execute conn "INSERT INTO users (name) VALUES (?)" (Only (T.pack ("rbench" <> show n)))
            pure (UserId n)
          let st0 = initialMarket (fromIntegral n)
          marketId <- createMarket archive (OwnedBy userId) (toStoredMarket Running st0)
          seedTicks archive marketId (benchTicks settings) st0
          pure marketId
        case marketIds of
          [] -> fail "at least one market is required"
          sampleMarket : _ -> do
            loadMs <- measureAverageMs 20 (loadMarket archive sampleMarket >>= evaluate)
            snapMs <- measureAverageMs 50 (readSnapshot reader sampleMarket >>= evaluate)
            histMs <- measureAverageMs 50 (readStockHistory reader sampleMarket "LUMO" >>= evaluate)
            focusMs <- measureAverageMs 100 (readFocus reader sampleMarket "LUMO" >>= evaluate)
            footMs <- measureAverageMs 50 (measureShardFootprints shards >>= evaluate)
            snapRps <-
              measureThroughput
                (benchWorkers settings)
                (benchSeconds settings)
                marketIds
                (\mid -> readSnapshot reader mid >>= evaluate)
            histRps <-
              measureThroughput
                (benchWorkers settings)
                (benchSeconds settings)
                marketIds
                (\mid -> readStockHistory reader mid "LUMO" >>= evaluate)
            putStrLn
              ( unwords
                  [ "markets=" <> show (benchMarkets settings)
                  , "ticks=" <> show (benchTicks settings)
                  , "shards=" <> show (shardCount shards)
                  , "readers_per_shard=" <> show (benchReadersPerShard settings)
                  , "workers=" <> show (benchWorkers settings)
                  , "capabilities=" <> show capabilities
                  , printf "load_ms=%.3f" loadMs
                  , printf "snapshot_ms=%.3f" snapMs
                  , printf "history_ms=%.3f" histMs
                  , printf "focus_ms=%.3f" focusMs
                  , printf "footprint_ms=%.3f" footMs
                  , "snapshot_rps=" <> show snapRps
                  , "history_rps=" <> show histRps
                  ]
              )
  removePathForcibly directory

seedTicks :: MarketArchive -> MarketId -> Int -> MarketState -> IO ()
seedTicks archive marketId total st0 = go total st0
  where
    go n st
      | n <= 0 = pure ()
      | otherwise = do
          let (next, delta) = stepMarket st
          _ <- evaluate next
          _ <- saveBatch archive (toWriteBatch marketId next delta)
          go (n - 1) next

measureAverageMs :: Int -> IO a -> IO Double
measureAverageMs iterations action = do
  started <- getMonotonicTime
  replicateM_ iterations action
  elapsed <- subtract started <$> getMonotonicTime
  pure ((elapsed * 1000.0) / fromIntegral iterations)

measureThroughput :: Int -> Int -> [MarketId] -> (MarketId -> IO a) -> IO Int
measureThroughput workers seconds marketIds action = do
  counter <- newIORef (0 :: Int)
  running <- newIORef True
  started <- getMonotonicTime
  doneVars <- forM [0 .. workers - 1] $ \idx -> do
    done <- newEmptyMVar
    let target = marketIds !! (idx `mod` length marketIds)
    _ <- forkIO (workerLoop counter running target action >> putMVar done ())
    pure done
  threadDelay (seconds * 1000000)
  writeIORef running False
  forM_ doneVars takeMVar
  elapsed <- subtract started <$> getMonotonicTime
  total <- readIORef counter
  pure (round (fromIntegral total / elapsed))

workerLoop :: IORef Int -> IORef Bool -> MarketId -> (MarketId -> IO a) -> IO ()
workerLoop counter running marketId action = loop
  where
    loop = do
      keepGoing <- readIORef running
      case keepGoing of
        False -> pure ()
        True -> do
          _ <- action marketId
          atomicModifyIORef' counter (\c -> (c + 1, ()))
          loop

loadSettings :: IO ReadBenchSettings
loadSettings =
  ReadBenchSettings
    <$> setting "BENCH_READ_MARKETS" 4
    <*> setting "BENCH_READ_TICKS" 600
    <*> setting "BENCH_READ_SHARDS" 2
    <*> setting "BENCH_READ_POOL" 6
    <*> setting "BENCH_READ_WORKERS" 8
    <*> setting "BENCH_READ_SECONDS" 2
  where
    setting name fallback = fromMaybe fallback . (>>= readMaybe) <$> lookupEnv name
