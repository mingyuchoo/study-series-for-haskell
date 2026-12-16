{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketReader
  ( sqliteMarketReader
  ) where

import Adapters.Sqlite.MarketRows
  ( CandleRow (..)
  , FlowRow (..)
  , StateRow (..)
  , TradeRow (..)
  , decodeJsonField
  , decodeSectors
  , loadRecentTradesIn
  , loadStateRowIn
  , loadStockSnapshotsIn
  , marketKey
  , orCorrupt
  , relativeDays
  , stateActivity
  )

import Application.Market.Roles (MarketReader (..))

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Maybe (MaybeT (..))

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), withTransaction)
import Database.SQLite.Simple.FromRow (FromRow (..), field)
import Database.SQLite.Simple.ToField (ToField (..))

import Domain.Market.Query
  ( CandleQuery (..)
  , FocusView (..)
  , MarketSnapshot (..)
  , SessionSummary (..)
  , StockHistory (..)
  )
import Domain.Market.Record (PulseRecord (..), absoluteDayIndex)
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

import Infrastructure.Concurrent (concurrently)
import Infrastructure.Database.Connection
  ( DbHandle
  , ReadSession (..)
  , queryInSession
  , tryWithReadSession
  , withReadSession
  )
import Infrastructure.Database.MarketShards (MarketShard (..), MarketShards, shardForKey)

sqliteMarketReader :: MarketShards -> MarketReader
sqliteMarketReader shards =
  MarketReader
    { readSnapshot = \marketId -> reading marketId (`snapshotOf` marketId)
    , readStockHistory = \marketId code ->
        readStockHistoryFrom (shardDbOf marketId) marketId code
    , readCandles = \marketId code candleQuery ->
        reading marketId (\session -> candlesOf session marketId code candleQuery)
    , readTrades = \marketId code before limit ->
        reading marketId (\session -> tradesOf session marketId code before limit)
    , readFocus = \marketId code -> reading marketId (\session -> focusOf session marketId code)
    , readPulses = \marketId session limit ->
        reading marketId (\readSession -> pulsesOf readSession marketId session limit)
    , readSessions = \marketId -> reading marketId (`sessionsOf` marketId)
    }
  where
    shardDbOf marketId = shardDatabase (shardForKey shards (marketKey marketId))
    reading :: MarketId -> (ReadSession -> MaybeT IO a) -> IO (Maybe a)
    reading marketId run =
      withReadSession
        (shardDbOf marketId)
        (\session -> withTransaction (readConnection session) (runMaybeT (run session)))

readStockHistoryFrom :: DbHandle -> MarketId -> T.Text -> IO (Maybe StockHistory)
readStockHistoryFrom shardDb marketId code =
  withReadSession shardDb $ \session -> do
    mSession <- runMaybeT (sessionForStock session marketId code)
    case mSession of
      Nothing -> pure Nothing
      Just sessionNo -> do
        parallel <-
          tryWithReadSession shardDb $ \spare ->
            concurrently
              (dailyCandlesBefore session marketId code (absoluteDayIndex sessionNo 0) dailyHistoryWindow)
              (sessionMinutes spare marketId code sessionNo maxBound)
        (days, minutes) <- case parallel of
          Just pair -> pure pair
          Nothing -> do
            days <-
              dailyCandlesBefore session marketId code (absoluteDayIndex sessionNo 0) dailyHistoryWindow
            minutes <- sessionMinutes session marketId code sessionNo maxBound
            pure (days, minutes)
        pure
          ( Just
              StockHistory
                { historyCode = code
                , historyDays = relativeDays sessionNo days
                , historyMinutes = minutes
                }
          )

currentSession :: ReadSession -> MarketId -> MaybeT IO Int
currentSession session marketId = stateSessionNo <$> MaybeT (loadStateRowIn session marketId)

sessionForStock :: ReadSession -> MarketId -> T.Text -> MaybeT IO Int
sessionForStock session marketId code = do
  rows <-
    lift $
      queryInSession
        session
        "SELECT m.session_no FROM market_state m JOIN stocks s ON s.code = ? WHERE m.market_id = ?"
        [toField code, toField (marketKey marketId)]
  MaybeT (pure (fromOnly <$> listToMaybe rows))

snapshotOf :: ReadSession -> MarketId -> MaybeT IO MarketSnapshot
snapshotOf session marketId = do
  row <- MaybeT (loadStateRowIn session marketId)
  sectors <- lift (orCorrupt (decodeSectors (stateSectors row)))
  stocks <- lift (loadStockSnapshotsIn session marketId (stateSessionNo row))
  pure
    MarketSnapshot
      { snapshotSessionNo = stateSessionNo row
      , snapshotClock = stateClock row
      , snapshotTicks = stateTicks row
      , snapshotActivity = stateActivity row
      , snapshotComposite = stateComposite row
      , snapshotBreadth = stateBreadth row
      , snapshotSectors = sectors
      , snapshotStocks = stocks
      }

candlesOf :: ReadSession -> MarketId -> T.Text -> CandleQuery -> MaybeT IO [Candle]
candlesOf session marketId code candleQuery = do
  sessionNo <- sessionForStock session marketId code
  lift $ case candleQuery of
    MinuteQuery targetSession limit ->
      sessionMinutes session marketId code (fromMaybe sessionNo targetSession) limit
    DailyQuery olderThan limit ->
      relativeDays sessionNo
        <$> dailyCandlesBefore session marketId code (absoluteDayIndex sessionNo olderThan) limit

sessionMinutes :: ReadSession -> MarketId -> T.Text -> Int -> Int -> IO [Candle]
sessionMinutes session marketId code sessionNo limit =
  reverse . candlesOfRows
    <$> queryInSession
      session
      "SELECT stock_code, t, o, h, l, c, v, a FROM candles_minute \
      \WHERE market_id = ? AND stock_code = ? AND session_no = ? \
      \ORDER BY t DESC LIMIT ?"
      [toField (marketKey marketId), toField code, toField sessionNo, toField limit]

dailyCandlesBefore :: ReadSession -> MarketId -> T.Text -> Int -> Int -> IO [Candle]
dailyCandlesBefore session marketId code dayIndexBound limit =
  reverse . candlesOfRows
    <$> queryInSession
      session
      "SELECT stock_code, day_index, o, h, l, c, v, a FROM candles_daily \
      \WHERE market_id = ? AND stock_code = ? AND day_index < ? \
      \ORDER BY day_index DESC LIMIT ?"
      [toField (marketKey marketId), toField code, toField dayIndexBound, toField limit]

candlesOfRows :: [CandleRow] -> [Candle]
candlesOfRows rows = [c | CandleRow _ c <- rows]

tradesOf :: ReadSession -> MarketId -> T.Text -> Maybe Int -> Int -> MaybeT IO [Trade]
tradesOf session marketId code before limit = do
  _ <- sessionForStock session marketId code
  rows <-
    lift $
      queryInSession
        session
        "SELECT id, stock_code, t, price, size, side FROM trades \
        \WHERE market_id = ? AND stock_code = ? AND id < ? ORDER BY id DESC LIMIT ?"
        [ toField (marketKey marketId)
        , toField code
        , toField (fromMaybe maxBound before)
        , toField limit
        ]
  pure [t | TradeRow t <- rows]

focusOf :: ReadSession -> MarketId -> T.Text -> MaybeT IO FocusView
focusOf session marketId code = do
  sessionNo <- sessionForStock session marketId code
  let key = [toField (marketKey marketId), toField code]
  bookRows <-
    lift $
      queryInSession
        session
        "SELECT bids, asks FROM order_book_snapshots WHERE market_id = ? AND stock_code = ?"
        key
  book <- lift (traverse (orCorrupt . bookFromRow) (listToMaybe bookRows))
  flowRows <-
    lift $
      queryInSession
        session
        "SELECT stock_code, buy_small, buy_medium, buy_large, buy_block, \
        \sell_small, sell_medium, sell_large, sell_block \
        \FROM trade_flows WHERE market_id = ? AND stock_code = ?"
        key
  trades <- lift (loadRecentTradesIn session marketId sessionNo code)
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

pulsesOf :: ReadSession -> MarketId -> Maybe Int -> Int -> MaybeT IO [PulseRecord]
pulsesOf session marketId targetSession limit = do
  current <- currentSession session marketId
  let sessionNo = fromMaybe current targetSession
      key = marketKey marketId
  pulseRows <-
    lift $
      reverse
        <$> queryInSession
          session
          "SELECT pulse, clock, composite, breadth_up, breadth_down, breadth_flat, updates_per_sec \
          \FROM market_pulses WHERE market_id = ? AND session_no = ? \
          \ORDER BY pulse DESC LIMIT ?"
          [toField key, toField sessionNo, toField limit]
  sectorRows <- case pulseRows of
    [] -> pure []
    PulseRow firstPulse _ _ _ _ : _ ->
      lift $
        queryInSession
          session
          "SELECT pulse, sector, change FROM sector_means \
          \WHERE market_id = ? AND session_no = ? AND pulse >= ? ORDER BY pulse, sector"
          [toField key, toField sessionNo, toField firstPulse]
  sectorsByPulse <- lift (orCorrupt (traverse sectorMeanOf sectorRows))
  let sectorMap = groupSectorsByPulse sectorsByPulse
  pure (map (pulseRecordOf sectorMap) pulseRows)

groupSectorsByPulse :: [(Int, SectorMean)] -> Map.Map Int [SectorMean]
groupSectorsByPulse = Map.map reverse . foldl' insertSector Map.empty
  where
    insertSector acc (pulse, sector) =
      Map.alter (Just . maybe [sector] (sector :)) pulse acc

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

sessionsOf :: ReadSession -> MarketId -> MaybeT IO [SessionSummary]
sessionsOf session marketId = do
  _ <- currentSession session marketId
  rows <-
    lift $
      queryInSession
        session
        "SELECT session_no, opened_at, closed_at FROM market_sessions \
        \WHERE market_id = ? ORDER BY session_no"
        [toField (marketKey marketId)]
  pure
    [ SessionSummary
        { summarySessionNo = sessionNo
        , summaryDayIndex = absoluteDayIndex sessionNo 0
        , summaryOpenedAt = openedAt
        , summaryClosedAt = closedAt
        }
    | (sessionNo, openedAt, closedAt) <- rows
    ]
