{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketReader
  ( sqliteMarketReader
  ) where

import Adapters.Sqlite.MarketRows
  ( CandleRow (..)
  , FlowRow (..)
  , StateRow (..)
  , TradeRow (..)
  , checkpointFromRow
  , decodeJsonField
  , loadRecentTrades
  , loadStateRow
  , loadStocks
  , marketKey
  , orCorrupt
  , relativeDays
  , stateActivity
  )

import Application.Market.Roles (MarketReader (..))

import Control.Monad (guard)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Maybe (MaybeT (..))

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple
  ( Connection
  , Only (..)
  , query
  , withTransaction
  )
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Market.Query
  ( CandleQuery (..)
  , FocusView (..)
  , MarketSnapshot (..)
  , SessionSummary (..)
  , StockHistory (..)
  )
import Domain.Market.Record (MarketCheckpoint (..), PulseRecord (..), absoluteDayIndex)
import Domain.Market.Session (dailyHistoryWindow)
import Domain.Market.Types
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketId
  , OrderBook (..)
  , SectorMean (..)
  , Trade
  , sectorFromId
  , sectorLabel
  )

import Infrastructure.Database.Connection (withReadConnection)
import Infrastructure.Database.MarketShards (MarketShard (..), MarketShards, shardForKey)

sqliteMarketReader :: MarketShards -> MarketReader
sqliteMarketReader shards =
  MarketReader
    { readSnapshot = \marketId -> reading marketId (`snapshotOf` marketId)
    , readStockHistory = \marketId code ->
        reading marketId (\conn -> stockHistoryOf conn marketId code)
    , readCandles = \marketId code candleQuery ->
        reading marketId (\conn -> candlesOf conn marketId code candleQuery)
    , readTrades = \marketId code before limit ->
        reading marketId (\conn -> tradesOf conn marketId code before limit)
    , readFocus = \marketId code -> reading marketId (\conn -> focusOf conn marketId code)
    , readPulses = \marketId session limit ->
        reading marketId (\conn -> pulsesOf conn marketId session limit)
    , readSessions = \marketId -> reading marketId (`sessionsOf` marketId)
    }
  where
    reading :: MarketId -> (Connection -> MaybeT IO a) -> IO (Maybe a)
    reading marketId run =
      withReadConnection
        (shardDatabase (shardForKey shards (marketKey marketId)))
        (\conn -> withTransaction conn (runMaybeT (run conn)))

currentSession :: Connection -> MarketId -> MaybeT IO Int
currentSession conn marketId = stateSessionNo <$> MaybeT (loadStateRow conn marketId)

requireStock :: Connection -> T.Text -> MaybeT IO ()
requireStock conn code = do
  rows <- lift (query conn "SELECT 1 FROM stocks WHERE code = ?" (Only code))
  guard (not (null (rows :: [Only Int])))

snapshotOf :: Connection -> MarketId -> MaybeT IO MarketSnapshot
snapshotOf conn marketId = do
  row <- MaybeT (loadStateRow conn marketId)
  checkpoint <- lift (orCorrupt (checkpointFromRow row))
  stocks <- lift (loadStocks conn marketId (checkpointSessionNo checkpoint))
  pure
    MarketSnapshot
      { snapshotSessionNo = checkpointSessionNo checkpoint
      , snapshotClock = checkpointClock checkpoint
      , snapshotTicks = checkpointTicks checkpoint
      , snapshotActivity = stateActivity row
      , snapshotComposite = checkpointComposite checkpoint
      , snapshotBreadth = checkpointBreadth checkpoint
      , snapshotSectors = checkpointSectors checkpoint
      , snapshotStocks = stocks
      }

stockHistoryOf :: Connection -> MarketId -> T.Text -> MaybeT IO StockHistory
stockHistoryOf conn marketId code = do
  sessionNo <- currentSession conn marketId
  requireStock conn code
  days <-
    lift $
      dailyCandlesBefore conn marketId code (absoluteDayIndex sessionNo 0) dailyHistoryWindow
  minutes <- lift (sessionMinutes conn marketId code sessionNo maxBound)
  pure
    StockHistory
      { historyCode = code
      , historyDays = relativeDays sessionNo days
      , historyMinutes = minutes
      }

candlesOf :: Connection -> MarketId -> T.Text -> CandleQuery -> MaybeT IO [Candle]
candlesOf conn marketId code candleQuery = do
  sessionNo <- currentSession conn marketId
  requireStock conn code
  lift $ case candleQuery of
    MinuteQuery session limit ->
      sessionMinutes conn marketId code (fromMaybe sessionNo session) limit
    DailyQuery olderThan limit ->
      relativeDays sessionNo
        <$> dailyCandlesBefore conn marketId code (absoluteDayIndex sessionNo olderThan) limit

sessionMinutes :: Connection -> MarketId -> T.Text -> Int -> Int -> IO [Candle]
sessionMinutes conn marketId code sessionNo limit =
  reverse . candlesOfRows
    <$> query
      conn
      "SELECT stock_code, t, o, h, l, c, v, a FROM candles_minute \
      \WHERE market_id = ? AND stock_code = ? AND session_no = ? \
      \ORDER BY t DESC LIMIT ?"
      (marketKey marketId, code, sessionNo, limit)

dailyCandlesBefore :: Connection -> MarketId -> T.Text -> Int -> Int -> IO [Candle]
dailyCandlesBefore conn marketId code dayIndexBound limit =
  reverse . candlesOfRows
    <$> query
      conn
      "SELECT stock_code, day_index, o, h, l, c, v, a FROM candles_daily \
      \WHERE market_id = ? AND stock_code = ? AND day_index < ? \
      \ORDER BY day_index DESC LIMIT ?"
      (marketKey marketId, code, dayIndexBound, limit)

candlesOfRows :: [CandleRow] -> [Candle]
candlesOfRows rows = [c | CandleRow _ c <- rows]

tradesOf :: Connection -> MarketId -> T.Text -> Maybe Int -> Int -> MaybeT IO [Trade]
tradesOf conn marketId code before limit = do
  _ <- currentSession conn marketId
  requireStock conn code
  rows <-
    lift $
      query
        conn
        "SELECT id, stock_code, t, price, size, side FROM trades \
        \WHERE market_id = ? AND stock_code = ? AND id < ? ORDER BY id DESC LIMIT ?"
        (marketKey marketId, code, fromMaybe maxBound before, limit)
  pure [t | TradeRow t <- rows]

focusOf :: Connection -> MarketId -> T.Text -> MaybeT IO FocusView
focusOf conn marketId code = do
  sessionNo <- currentSession conn marketId
  requireStock conn code
  let key = (marketKey marketId, code)
  bookRows <-
    lift $
      query
        conn
        "SELECT bids, asks FROM order_book_snapshots WHERE market_id = ? AND stock_code = ?"
        key
  book <- lift (traverse (orCorrupt . bookFromRow) (listToMaybe bookRows))
  flowRows <-
    lift $
      query
        conn
        "SELECT stock_code, buy_small, buy_medium, buy_large, buy_block, \
        \sell_small, sell_medium, sell_large, sell_block \
        \FROM trade_flows WHERE market_id = ? AND stock_code = ?"
        key
  trades <- lift (loadRecentTrades conn marketId sessionNo code)
  pure
    FocusView
      { focusCode = code
      , focusBook = book
      , focusFlow = listToMaybe [flow | FlowRow (_, flow) <- flowRows]
      , focusTrades = trades
      }

bookFromRow :: (T.Text, T.Text) -> Either T.Text OrderBook
bookFromRow (bids, asks) =
  OrderBook <$> decodeLevels "bids" bids <*> decodeLevels "asks" asks
  where
    decodeLevels name raw = map (uncurry BookLevel) <$> decodeJsonField name raw

data PulseRow = PulseRow !Int !Int !Double !Breadth !Int

instance FromRow PulseRow where
  fromRow =
    PulseRow
      <$> field
      <*> field
      <*> field
      <*> (Breadth <$> field <*> field <*> field)
      <*> field

pulsesOf :: Connection -> MarketId -> Maybe Int -> Int -> MaybeT IO [PulseRecord]
pulsesOf conn marketId session limit = do
  current <- currentSession conn marketId
  let sessionNo = fromMaybe current session
      key = marketKey marketId
  pulseRows <-
    lift $
      reverse
        <$> query
          conn
          "SELECT pulse, clock, composite, breadth_up, breadth_down, breadth_flat, updates_per_sec \
          \FROM market_pulses WHERE market_id = ? AND session_no = ? \
          \ORDER BY pulse DESC LIMIT ?"
          (key, sessionNo, limit)
  sectorRows <- case pulseRows of
    [] -> pure []
    PulseRow firstPulse _ _ _ _ : _ ->
      lift $
        query
          conn
          "SELECT pulse, sector, change FROM sector_means \
          \WHERE market_id = ? AND session_no = ? AND pulse >= ? ORDER BY pulse, sector"
          (key, sessionNo, firstPulse)
  sectorsByPulse <- lift (orCorrupt (traverse sectorMeanOf sectorRows))
  let sectorMap = Map.fromListWith (flip (<>)) [(pulse, [s]) | (pulse, s) <- sectorsByPulse]
  pure (map (pulseRecordOf sectorMap) pulseRows)

sectorMeanOf :: (Int, T.Text, Double) -> Either T.Text (Int, SectorMean)
sectorMeanOf (pulse, sid, change) =
  maybe
    (Left ("unknown sector " <> sid))
    (\sector -> Right (pulse, SectorMean sid (sectorLabel sector) change))
    (sectorFromId sid)

pulseRecordOf :: Map.Map Int [SectorMean] -> PulseRow -> PulseRecord
pulseRecordOf sectorMap (PulseRow pulse clock composite breadth updates) =
  PulseRecord
    { pulseRecordNo = pulse
    , pulseRecordClock = clock
    , pulseRecordComposite = composite
    , pulseRecordBreadth = breadth
    , pulseRecordSectors = Map.findWithDefault [] pulse sectorMap
    , pulseRecordUpdatesPerSec = updates
    }

sessionsOf :: Connection -> MarketId -> MaybeT IO [SessionSummary]
sessionsOf conn marketId = do
  _ <- currentSession conn marketId
  rows <-
    lift $
      query
        conn
        "SELECT session_no, opened_at, closed_at FROM market_sessions \
        \WHERE market_id = ? ORDER BY session_no"
        (Only (marketKey marketId))
  pure
    [ SessionSummary
        { summarySessionNo = sessionNo
        , summaryDayIndex = absoluteDayIndex sessionNo 0
        , summaryOpenedAt = openedAt
        , summaryClosedAt = closedAt
        }
    | (sessionNo, openedAt, closedAt) <- rows
    ]
