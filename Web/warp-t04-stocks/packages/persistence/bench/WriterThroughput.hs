{-# LANGUAGE OverloadedStrings #-}

module Main
  ( main
  ) where

import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive (..))

import Control.Concurrent (forkIO, getNumCapabilities, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (bracket, evaluate)
import Control.Monad (forM, forM_)

import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute)

import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Record (coalesceWriteBatches, toStoredMarket, toWriteBatch)
import Domain.Market.Simulation (MarketState, initialMarket, stepMarket, stepMarketBatch)
import Domain.Market.Types (MarketActivity (..), MarketId)
import Domain.SharedKernel (UserId (..))

import GHC.Clock (getMonotonicTime)

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , closeDatabase
  , initializeDatabase
  , withWriteConnection
  )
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

import Text.Read (readMaybe)

data BenchSettings = BenchSettings
  { benchMarkets :: !Int
  , benchSeconds :: !Int
  , benchShards :: !Int
  , benchBatchTicks :: !Int
  }

main :: IO ()
main = do
  settings <- loadSettings
  capabilities <- getNumCapabilities
  directory <- (</> "stocks-writer-bench") <$> getTemporaryDirectory
  removePathForcibly directory
  createDirectoryIfMissing True directory
  let databasePath = directory </> "bench.db"
      databaseSettings = DatabaseSettings databasePath capabilities
      shardSettings = ShardSettings databasePath (benchShards settings) 2
  bracket (initializeDatabase databaseSettings) closeDatabase $ \db ->
    bracket (openMarketShards db shardSettings) closeMarketShards $ \shards ->
      withShardedWriter shards 256 $ \writers -> do
        let archive = sqliteMarketArchive db shards writers (Clock (pure "2026-12-12T00:00:00Z"))
        markets <- forM [1 .. benchMarkets settings] $ \n -> do
          userId <- withWriteConnection db $ \conn -> do
            execute conn "INSERT INTO users (name) VALUES (?)" (Only (T.pack ("bench" <> show n)))
            pure (UserId n)
          let st = initialMarket (fromIntegral n)
          marketId <- createMarket archive (OwnedBy userId) (toStoredMarket Running st)
          pure (marketId, st)
        batchCounter <- newIORef (0 :: Int)
        tickCounter <- newIORef (0 :: Int)
        running <- newIORef True
        started <- getMonotonicTime
        finished <- forM markets $ \(marketId, st) -> do
          done <- newEmptyMVar
          _ <-
            forkIO
              ( driveMarket
                  archive
                  (benchBatchTicks settings)
                  batchCounter
                  tickCounter
                  running
                  marketId
                  st
                  >> putMVar done ()
              )
          pure done
        threadDelay (benchSeconds settings * 1000000)
        writeIORef running False
        forM_ finished takeMVar
        elapsed <- subtract started <$> getMonotonicTime
        totalBatches <- readIORef batchCounter
        totalTicks <- readIORef tickCounter
        putStrLn
          ( unwords
              [ "markets=" <> show (benchMarkets settings)
              , "shards=" <> show (shardCount shards)
              , "batch_ticks=" <> show (benchBatchTicks settings)
              , "capabilities=" <> show capabilities
              , "batches=" <> show totalBatches
              , "batches_per_sec=" <> show (round (fromIntegral totalBatches / elapsed) :: Int)
              , "ticks_per_sec=" <> show (round (fromIntegral totalTicks / elapsed) :: Int)
              , "market_ticks_per_sec="
                  <> show
                    (fromIntegral totalTicks / elapsed / fromIntegral (benchMarkets settings) :: Double)
              ]
          )
  removePathForcibly directory

driveMarket
  :: MarketArchive
  -> Int
  -> IORef Int
  -> IORef Int
  -> IORef Bool
  -> MarketId
  -> MarketState
  -> IO ()
driveMarket archive batchTicks batchCounter tickCounter running marketId = loop
  where
    loop st = do
      keepGoing <- readIORef running
      case keepGoing of
        False -> pure ()
        True
          | batchTicks <= 1 -> do
              let (next, delta) = stepMarket st
              _ <- evaluate next
              _ <- saveBatch archive (toWriteBatch marketId next delta)
              atomicModifyIORef' batchCounter (\c -> (c + 1, ()))
              atomicModifyIORef' tickCounter (\c -> (c + 1, ()))
              loop next
          | otherwise -> do
              let steps = stepMarketBatch batchTicks st
                  batches = [toWriteBatch marketId next delta | (next, delta) <- steps]
              case (coalesceWriteBatches batches, reverse steps) of
                (Just merged, (finalState, _) : _) -> do
                  _ <- evaluate finalState
                  _ <- saveBatch archive merged
                  atomicModifyIORef' batchCounter (\c -> (c + 1, ()))
                  atomicModifyIORef' tickCounter (\c -> (c + length steps, ()))
                  loop finalState
                _ -> pure ()

loadSettings :: IO BenchSettings
loadSettings =
  BenchSettings
    <$> setting "BENCH_MARKETS" 200
    <*> setting "BENCH_SECONDS" 10
    <*> setting "BENCH_SHARDS" 1
    <*> (max 1 <$> setting "BENCH_BATCH_TICKS" 1)
  where
    setting name fallback = fromMaybe fallback . (>>= readMaybe) <$> lookupEnv name
