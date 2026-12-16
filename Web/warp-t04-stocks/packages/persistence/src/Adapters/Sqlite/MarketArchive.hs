{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketArchive
  ( MarketDataCorrupt (..)
  , sqliteMarketArchive
  ) where

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive (..), SaveOutcome (..))

import Control.Exception (bracket)

import Data.Foldable (toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Data.Traversable (for)
import Data.Vector.Unboxed qualified as VU

import Database.SQLite.Simple
  ( Connection
  , Only (..)
  , SQLData
  , changes
  , execute
  , executeMany
  , lastInsertRowId
  , query
  , query_
  , withTransaction
  )
import Database.SQLite.Simple.ToField (ToField (..))

import Domain.Market.Access (MarketOwner (..), ownerUserId)
import Domain.Market.Record
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , StoredMarket (..)
  , absoluteDayIndex
  , quoteRecordOf
  )
import Domain.Market.Types
  ( Breadth (..)
  , Candle (..)
  , MarketActivity
  , MarketId (..)
  , Stock (..)
  , sectorId
  )

import Adapters.Sqlite.MarketWrites
  ( EncodedBatch (..)
  , RowSet (..)
  , dailyCandleRowSet
  , encodeBatch
  , flowRowSet
  , forceEncodedBatch
  , minuteCandleRowSet
  , quoteRowSet
  , tradeRowSet
  )

import Adapters.Sqlite.MarketRows
  ( FlowRow (..)
  , MarketDataCorrupt (..)
  , StateRow
  , StockRow (..)
  , activityFlag
  , assembleStocks
  , checkpointFromRow
  , encodeJsonText
  , encodeSectors
  , loadDailyCandleRowsIn
  , loadFlowRowsIn
  , loadMinuteCandleRowsIn
  , loadRecentTradesIn
  , loadStateRowIn
  , loadStockRowsIn
  , loadStocksIn
  , marketKey
  , orCorrupt
  , stateActivity
  )

import Domain.SharedKernel (UserId (..))
import Infrastructure.Concurrent
  ( concurrently3
  , mapConcurrently
  , partitionBalanced
  )
import Infrastructure.Database.Connection
  ( DbHandle
  , ReadSession (..)
  , queryInSession
  , readerPoolSize
  , withReadSession
  , withWriteConnection
  )

import Infrastructure.Database.GroupCommitWriter
  ( WriteSession (..)
  , executeInSession
  , submitWrite
  )
import Infrastructure.Database.MarketShards
  ( MarketShard (..)
  , MarketShards
  , shardForKey
  , withShardWriteConnection
  )
import Infrastructure.Database.PreparedStatements
  ( closePreparedStatements
  , newPreparedStatements
  )
import Infrastructure.Database.ShardedWriter (ShardedWriter, writerForKey)

sqliteMarketArchive :: DbHandle -> MarketShards -> ShardedWriter -> Clock -> MarketArchive
sqliteMarketArchive db shards writers clock =
  MarketArchive
    { findMarket = \owner -> withReadSession db (`findMarketIn` owner)
    , createMarket = createMarketFor db shards clock
    , loadMarket = \marketId -> loadMarketFrom (shardDatabaseOf marketId) marketId
    , saveBatch = \batch -> do
        now <- currentTimestamp clock
        encoded <- forceEncodedBatch (encodeBatch now batch)
        submitWrite (writerOf (batchMarketId batch)) (`saveEncodedBatch` encoded)
    , saveActivity = \marketId activity ->
        submitWrite (writerOf marketId) (\session -> saveActivityOf session marketId activity)
    }
  where
    shardDatabaseOf = shardDatabase . shardForKey shards . marketKey
    writerOf = writerForKey writers . marketKey

findMarketIn :: ReadSession -> MarketOwner -> IO (Maybe MarketId)
findMarketIn session owner = do
  rows <- case owner of
    OwnedBy userId ->
      queryInSession
        session
        "SELECT id FROM markets WHERE owner_user_id = ?"
        [toField (userIdNumber userId)]
    Guest ->
      queryInSession session "SELECT id FROM markets WHERE is_guest = 1" []
  pure (MarketId . fromOnly <$> listToMaybe rows)

findMarketOf :: Connection -> MarketOwner -> IO (Maybe MarketId)
findMarketOf conn owner = do
  rows <- case owner of
    OwnedBy userId ->
      query conn "SELECT id FROM markets WHERE owner_user_id = ?" (Only (userIdNumber userId))
    Guest -> query_ conn "SELECT id FROM markets WHERE is_guest = 1"
  pure (MarketId . fromOnly <$> listToMaybe rows)

createMarketFor
  :: DbHandle -> MarketShards -> Clock -> MarketOwner -> StoredMarket -> IO MarketId
createMarketFor db shards clock owner stored = do
  now <- currentTimestamp clock
  withWriteConnection db $ \conn -> withTransaction conn $ do
    existing <- findMarketOf conn owner
    maybe (registerMarket conn shards now owner stored) pure existing

registerMarket
  :: Connection -> MarketShards -> T.Text -> MarketOwner -> StoredMarket -> IO MarketId
registerMarket conn shards now owner stored = do
  execute
    conn
    "INSERT INTO markets (owner_user_id, is_guest, created_at) VALUES (?, ?, ?)"
    (userIdNumber <$> ownerUserId owner, owner == Guest, now)
  marketId <- MarketId . fromIntegral <$> lastInsertRowId conn
  withShardWriteConnection shards (marketKey marketId) $ \shardConn ->
    withTransaction shardConn (insertMarketData shardConn now marketId stored)
  pure marketId

insertMarketData :: Connection -> T.Text -> MarketId -> StoredMarket -> IO ()
insertMarketData conn now marketId stored = do
  let checkpoint = storedCheckpoint stored
      sessionNo = checkpointSessionNo checkpoint
      stocks = storedStocks stored
  executeMany
    conn
    "INSERT OR IGNORE INTO stocks (code, name, sector, tick_size, sigma, display_order) \
    \VALUES (?, ?, ?, ?, ?, ?)"
    (zipWith stockMasterRow [0 :: Int ..] stocks)
  execute
    conn
    "INSERT INTO market_state \
    \(market_id, session_no, clock, ticks, pulse, composite, last_mean, \
    \breadth_up, breadth_down, breadth_flat, sectors, others, trade_id, rng_state, \
    \updates_in_second, running, updated_at) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
    (marketStateRow marketId now (storedActivity stored) checkpoint)
  execute
    conn
    "INSERT INTO market_sessions (market_id, session_no, opened_at) VALUES (?, ?, ?)"
    (marketKey marketId, sessionNo, now)
  bracket newPreparedStatements closePreparedStatements $ \statements -> do
    let session = WriteSession conn statements
    traverse_
      (executeRowSetIn session)
      [ quoteRowSet marketId (checkpointTicks checkpoint) (map quoteRecordOf stocks)
      , minuteCandleRowSet
          marketId
          sessionNo
          [(stockCode s, c) | s <- stocks, c <- toList (stockMinutes s)]
      , dailyCandleRowSet
          marketId
          [(stockCode s, absoluteDayIndex sessionNo (candleT c), c) | s <- stocks, c <- stockDays s]
      , tradeRowSet marketId sessionNo (concat (Map.elems (storedRecentTrades stored)))
      , flowRowSet marketId (storedFlows stored)
      ]

stockMasterRow :: Int -> Stock -> [SQLData]
stockMasterRow order s =
  [ toField (stockCode s)
  , toField (stockName s)
  , toField (sectorId (stockSector s))
  , toField (stockTick s)
  , toField (stockSigma s)
  , toField order
  ]

marketStateRow :: MarketId -> T.Text -> MarketActivity -> MarketCheckpoint -> [SQLData]
marketStateRow marketId now activity cp =
  [ toField (marketKey marketId)
  , toField (checkpointSessionNo cp)
  , toField (checkpointClock cp)
  , toField (checkpointTicks cp)
  , toField (checkpointPulse cp)
  , toField (checkpointComposite cp)
  , toField (checkpointLastMean cp)
  , toField (breadthUp (checkpointBreadth cp))
  , toField (breadthDown (checkpointBreadth cp))
  , toField (breadthFlat (checkpointBreadth cp))
  , toField (encodeSectors (checkpointSectors cp))
  , toField (encodeJsonText (VU.toList (checkpointOthers cp)))
  , toField (checkpointTradeId cp)
  , toField (toInteger (checkpointRng cp))
  , toField (checkpointUpdatesInSecond cp)
  , toField (activityFlag activity)
  , toField now
  ]

saveEncodedBatch :: WriteSession -> EncodedBatch -> IO SaveOutcome
saveEncodedBatch session batch = do
  executeRowSetIn session (encodedCheckpoint batch)
  updated <- changes (sessionConnection session)
  case updated of
    0 -> pure MarketMissing
    _ -> traverse_ (executeRowSetIn session) (encodedRowSets batch) >> pure BatchSaved

executeRowSetIn :: WriteSession -> RowSet -> IO ()
executeRowSetIn session rowSet =
  executeInSession session (rowSetSql rowSet) (rowSetRows rowSet)

saveActivityOf :: WriteSession -> MarketId -> MarketActivity -> IO ()
saveActivityOf session marketId activity =
  executeInSession
    session
    "UPDATE market_state SET running = ? WHERE market_id = ?"
    [[toField (activityFlag activity), toField (marketKey marketId)]]

loadMarketFrom :: DbHandle -> MarketId -> IO (Maybe StoredMarket)
loadMarketFrom shardDb marketId
  | readerPoolSize shardDb <= 1 =
      withReadSession
        shardDb
        (\session -> withTransaction (readConnection session) (loadMarketIn session marketId))
  | otherwise = do
      header <- withReadSession shardDb (`loadMarketHeaderIn` marketId)
      traverse (loadStoredMarketParallel shardDb marketId) header

loadMarketHeaderIn
  :: ReadSession -> MarketId -> IO (Maybe (StateRow, [StockRow], [FlowRow]))
loadMarketHeaderIn session marketId = do
  mRow <- loadStateRowIn session marketId
  for mRow $ \row -> do
    stockRows <- loadStockRowsIn session marketId
    flowRows <- loadFlowRowsIn session marketId
    pure (row, stockRows, flowRows)

loadMarketIn :: ReadSession -> MarketId -> IO (Maybe StoredMarket)
loadMarketIn session marketId =
  loadStateRowIn session marketId >>= traverse (loadStoredMarketIn session marketId)

loadStoredMarketIn :: ReadSession -> MarketId -> StateRow -> IO StoredMarket
loadStoredMarketIn session marketId row = do
  checkpoint <- orCorrupt (checkpointFromRow row)
  let sessionNo = checkpointSessionNo checkpoint
  stocks <- loadStocksIn session marketId sessionNo
  flowRows <- loadFlowRowsIn session marketId
  recentTrades <-
    traverse (loadRecentTradesIn session marketId sessionNo . stockCode) stocks
  pure
    StoredMarket
      { storedCheckpoint = checkpoint
      , storedActivity = stateActivity row
      , storedStocks = stocks
      , storedRecentTrades = Map.fromList (zip (map stockCode stocks) recentTrades)
      , storedFlows = Map.fromList [entry | FlowRow entry <- flowRows]
      }

loadStoredMarketParallel
  :: DbHandle -> MarketId -> (StateRow, [StockRow], [FlowRow]) -> IO StoredMarket
loadStoredMarketParallel shardDb marketId (row, stockRows, flowRows) = do
  checkpoint <- orCorrupt (checkpointFromRow row)
  let sessionNo = checkpointSessionNo checkpoint
      tradeWorkers = max 1 (min 2 (readerPoolSize shardDb - 2))
      codeChunks = partitionBalanced tradeWorkers (map stockRowCode stockRows)
  (minuteRows, dailyRows, tradeGroups) <-
    concurrently3
      (withReadSession shardDb (\s -> loadMinuteCandleRowsIn s marketId sessionNo))
      (withReadSession shardDb (\s -> loadDailyCandleRowsIn s marketId sessionNo))
      ( mapConcurrently
          ( \codes ->
              withReadSession shardDb $ \session ->
                traverse (\code -> (code,) <$> loadRecentTradesIn session marketId sessionNo code) codes
          )
          codeChunks
      )
  stocks <- assembleStocks sessionNo stockRows minuteRows dailyRows
  pure
    StoredMarket
      { storedCheckpoint = checkpoint
      , storedActivity = stateActivity row
      , storedStocks = stocks
      , storedRecentTrades = Map.fromList (concat tradeGroups)
      , storedFlows = Map.fromList [entry | FlowRow entry <- flowRows]
      }
