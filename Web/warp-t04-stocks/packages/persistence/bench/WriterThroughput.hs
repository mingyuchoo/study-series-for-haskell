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
import Infrastructure.Database.MarketShards
  ( ShardSettings (..)
  , closeMarketShards
  , openMarketShards
  , shardCount
  )
import Infrastructure.Database.ShardedWriter (withShardedWriter)

import Database.SQLite.Simple (Only (..), execute)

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
        counter <- newIORef (0 :: Int)
        running <- newIORef True
        started <- getMonotonicTime
        finished <- forM markets $ \(marketId, st) -> do
          done <- newEmptyMVar
          _ <- forkIO (driveMarket archive counter running marketId st >> putMVar done ())
          pure done
        threadDelay (benchSeconds settings * 1000000)
        writeIORef running False
        forM_ finished takeMVar
        elapsed <- subtract started <$> getMonotonicTime
        total <- readIORef counter
        putStrLn
          ( unwords
              [ "markets=" <> show (benchMarkets settings)
              , "shards=" <> show (shardCount shards)
              , "capabilities=" <> show capabilities
              , "batches=" <> show total
              , "batches_per_sec=" <> show (round (fromIntegral total / elapsed) :: Int)
              , "market_ticks_per_sec="
                  <> show (fromIntegral total / elapsed / fromIntegral (benchMarkets settings) :: Double)
              ]
          )
  removePathForcibly directory

driveMarket
  :: MarketArchive -> IORef Int -> IORef Bool -> MarketId -> MarketState -> IO ()
driveMarket archive counter running marketId = loop
  where
    loop st = do
      keepGoing <- readIORef running
      case keepGoing of
        False -> pure ()
        True -> do
          let (next, delta) = stepMarket st
          _ <- evaluate next
          _ <- saveBatch archive (toWriteBatch marketId next delta)
          atomicModifyIORef' counter (\c -> (c + 1, ()))
          loop next

loadSettings :: IO BenchSettings
loadSettings =
  BenchSettings
    <$> setting "BENCH_MARKETS" 200
    <*> setting "BENCH_SECONDS" 10
    <*> setting "BENCH_SHARDS" 1
  where
    setting name fallback = fromMaybe fallback . (>>= readMaybe) <$> lookupEnv name
