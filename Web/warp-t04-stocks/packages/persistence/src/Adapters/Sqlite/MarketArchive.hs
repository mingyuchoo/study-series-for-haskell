{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketArchive
  ( MarketDataCorrupt (..)
  , sqliteMarketArchive
  ) where

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive (..), SaveOutcome (..))

import Control.Monad (when)

import Data.Foldable (toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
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
  , PulseRecord (..)
  , QuoteRecord (..)
  , StoredMarket (..)
  , absoluteDayIndex
  , closedSessionDayIndex
  , isSnapshotBatch
  , quoteRecordOf
  )
import Domain.Market.Types
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketActivity
  , MarketId (..)
  , OrderBook (..)
  , Quote (..)
  , SectorMean (..)
  , SessionClose (..)
  , Stock (..)
  , Trade (..)
  , TradeFlow (..)
  , sectorId
  )

import Adapters.Sqlite.MarketRows
  ( FlowRow (..)
  , MarketDataCorrupt (..)
  , StateRow
  , activityFlag
  , checkpointFromRow
  , encodeJsonText
  , encodeSectors
  , loadRecentTrades
  , loadStateRow
  , loadStocks
  , marketKey
  , orCorrupt
  , stateActivity
  )

import Domain.SharedKernel (UserId (..))
import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

import Infrastructure.Database.GroupCommitWriter (GroupCommitWriter, submitWrite)

sqliteMarketArchive :: DbHandle -> GroupCommitWriter -> Clock -> MarketArchive
sqliteMarketArchive db writer clock =
  MarketArchive
    { findMarket = \owner -> withReadConnection db (`findMarketOf` owner)
    , createMarket = createMarketFor db clock
    , loadMarket = \marketId ->
        withReadConnection db (\conn -> withTransaction conn (loadMarketOf conn marketId))
    , saveBatch = \batch -> do
        now <- currentTimestamp clock
        submitWrite writer (\conn -> saveBatchOf conn now batch)
    , saveActivity = \marketId activity ->
        submitWrite writer (\conn -> saveActivityOf conn marketId activity)
    }

findMarketOf :: Connection -> MarketOwner -> IO (Maybe MarketId)
findMarketOf conn owner = do
  rows <- case owner of
    OwnedBy userId ->
      query conn "SELECT id FROM markets WHERE owner_user_id = ?" (Only (userIdNumber userId))
    Guest -> query_ conn "SELECT id FROM markets WHERE is_guest = 1"
  pure (MarketId . fromOnly <$> listToMaybe rows)

createMarketFor :: DbHandle -> Clock -> MarketOwner -> StoredMarket -> IO MarketId
createMarketFor db clock owner stored = do
  now <- currentTimestamp clock
  withWriteConnection db $ \conn -> withTransaction conn $ do
    existing <- findMarketOf conn owner
    maybe (insertMarket conn now owner stored) pure existing

insertMarket :: Connection -> T.Text -> MarketOwner -> StoredMarket -> IO MarketId
insertMarket conn now owner stored = do
  execute
    conn
    "INSERT INTO markets (owner_user_id, is_guest, created_at) VALUES (?, ?, ?)"
    (userIdNumber <$> ownerUserId owner, owner == Guest, now)
  marketId <- MarketId . fromIntegral <$> lastInsertRowId conn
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
  upsertQuotes conn marketId (checkpointTicks checkpoint) (map quoteRecordOf stocks)
  upsertMinuteCandles
    conn
    marketId
    sessionNo
    [(stockCode s, c) | s <- stocks, c <- toList (stockMinutes s)]
  insertDailyCandles
    conn
    marketId
    [(stockCode s, absoluteDayIndex sessionNo (candleT c), c) | s <- stocks, c <- stockDays s]
  insertTrades conn marketId sessionNo (concat (Map.elems (storedRecentTrades stored)))
  upsertFlows conn marketId (storedFlows stored)
  pure marketId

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

saveBatchOf :: Connection -> T.Text -> MarketWriteBatch -> IO SaveOutcome
saveBatchOf conn now batch = do
  updateCheckpoint conn (batchMarketId batch) now (batchCheckpoint batch)
  updated <- changes conn
  case updated of
    0 -> pure MarketMissing
    _ -> saveBatchRows conn now batch >> pure BatchSaved

saveBatchRows :: Connection -> T.Text -> MarketWriteBatch -> IO ()
saveBatchRows conn now batch = do
  let marketId = batchMarketId batch
      checkpoint = batchCheckpoint batch
      tickSession = batchTickSessionNo batch
  when (isSnapshotBatch batch) (updateAggregates conn marketId checkpoint)
  upsertQuotes conn marketId (checkpointTicks checkpoint) (batchQuotes batch)
  upsertMinuteCandles conn marketId tickSession (batchMinuteCandles batch)
  insertTrades conn marketId tickSession (batchTrades batch)
  upsertBooks conn marketId (checkpointTicks checkpoint) (batchBooks batch)
  upsertFlows conn marketId (batchFlows batch)
  traverse_ (insertPulse conn marketId tickSession) (batchPulse batch)
  traverse_
    (recordSessionClose conn marketId now (checkpointSessionNo checkpoint))
    (batchSessionClose batch)

saveActivityOf :: Connection -> MarketId -> MarketActivity -> IO ()
saveActivityOf conn marketId activity =
  execute
    conn
    "UPDATE market_state SET running = ? WHERE market_id = ?"
    (activityFlag activity, marketKey marketId)

updateCheckpoint :: Connection -> MarketId -> T.Text -> MarketCheckpoint -> IO ()
updateCheckpoint conn marketId now cp =
  execute
    conn
    "UPDATE market_state SET \
    \session_no = ?, clock = ?, ticks = ?, pulse = ?, composite = ?, last_mean = ?, \
    \trade_id = ?, rng_state = ?, updates_in_second = ?, updated_at = ? \
    \WHERE market_id = ?"
    [ toField (checkpointSessionNo cp)
    , toField (checkpointClock cp)
    , toField (checkpointTicks cp)
    , toField (checkpointPulse cp)
    , toField (checkpointComposite cp)
    , toField (checkpointLastMean cp)
    , toField (checkpointTradeId cp)
    , toField (toInteger (checkpointRng cp))
    , toField (checkpointUpdatesInSecond cp)
    , toField now
    , toField (marketKey marketId)
    ]

updateAggregates :: Connection -> MarketId -> MarketCheckpoint -> IO ()
updateAggregates conn marketId cp =
  execute
    conn
    "UPDATE market_state SET \
    \breadth_up = ?, breadth_down = ?, breadth_flat = ?, sectors = ?, others = ? \
    \WHERE market_id = ?"
    [ toField (breadthUp (checkpointBreadth cp))
    , toField (breadthDown (checkpointBreadth cp))
    , toField (breadthFlat (checkpointBreadth cp))
    , toField (encodeSectors (checkpointSectors cp))
    , toField (encodeJsonText (VU.toList (checkpointOthers cp)))
    , toField (marketKey marketId)
    ]

upsertQuotes :: Connection -> MarketId -> Int -> [QuoteRecord] -> IO ()
upsertQuotes conn marketId ticks records =
  executeMany
    conn
    "INSERT INTO quotes \
    \(market_id, stock_code, anchor, last, open, high, low, prev_close, volume, turnover, \
    \dir, changed_at, ticks) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code) DO UPDATE SET \
    \anchor = excluded.anchor, last = excluded.last, open = excluded.open, \
    \high = excluded.high, low = excluded.low, prev_close = excluded.prev_close, \
    \volume = excluded.volume, turnover = excluded.turnover, dir = excluded.dir, \
    \changed_at = excluded.changed_at, ticks = excluded.ticks"
    (map quoteRow records)
  where
    quoteRow r =
      let q = quoteRecordQuote r
       in [ toField (marketKey marketId)
          , toField (quoteRecordCode r)
          , toField (quoteRecordAnchor r)
          , toField (quoteLast q)
          , toField (quoteOpen q)
          , toField (quoteHigh q)
          , toField (quoteLow q)
          , toField (quotePrevClose q)
          , toField (quoteVolume q)
          , toField (quoteTurnover q)
          , toField (quoteDir q)
          , toField (quoteChangedAt q)
          , toField ticks
          ]

upsertMinuteCandles :: Connection -> MarketId -> Int -> [(T.Text, Candle)] -> IO ()
upsertMinuteCandles conn marketId sessionNo candles =
  executeMany
    conn
    "INSERT INTO candles_minute (market_id, stock_code, session_no, t, o, h, l, c, v, a) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code, session_no, t) DO UPDATE SET \
    \o = excluded.o, h = excluded.h, l = excluded.l, c = excluded.c, \
    \v = excluded.v, a = excluded.a"
    [ [toField (marketKey marketId), toField code, toField sessionNo] <> candleFields c
    | (code, c) <- candles
    ]

insertDailyCandles :: Connection -> MarketId -> [(T.Text, Int, Candle)] -> IO ()
insertDailyCandles conn marketId candles =
  executeMany
    conn
    "INSERT INTO candles_daily (market_id, stock_code, day_index, o, h, l, c, v, a) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
    [ [toField (marketKey marketId), toField code, toField dayIndex] <> drop 1 (candleFields c)
    | (code, dayIndex, c) <- candles
    ]

candleFields :: Candle -> [SQLData]
candleFields c =
  [ toField (candleT c)
  , toField (candleO c)
  , toField (candleH c)
  , toField (candleL c)
  , toField (candleC c)
  , toField (candleV c)
  , toField (candleA c)
  ]

insertTrades :: Connection -> MarketId -> Int -> [Trade] -> IO ()
insertTrades conn marketId sessionNo trades =
  executeMany
    conn
    "INSERT INTO trades (market_id, id, stock_code, session_no, t, price, size, side) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
    [ [ toField (marketKey marketId)
      , toField (tradeId t)
      , toField (tradeCode t)
      , toField sessionNo
      , toField (tradeT t)
      , toField (tradePrice t)
      , toField (tradeSize t)
      , toField (tradeSide t)
      ]
    | t <- trades
    ]

upsertBooks :: Connection -> MarketId -> Int -> Map.Map T.Text OrderBook -> IO ()
upsertBooks conn marketId ticks books =
  executeMany
    conn
    "INSERT INTO order_book_snapshots (market_id, stock_code, ticks, bids, asks) \
    \VALUES (?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code) DO UPDATE SET \
    \ticks = excluded.ticks, bids = excluded.bids, asks = excluded.asks"
    [ ( marketKey marketId
      , code
      , ticks
      , encodeLevels (bookBids book)
      , encodeLevels (bookAsks book)
      )
    | (code, book) <- Map.toList books
    ]
  where
    encodeLevels levels = encodeJsonText [(levelPrice l, levelSize l) | l <- levels]

upsertFlows :: Connection -> MarketId -> Map.Map T.Text TradeFlow -> IO ()
upsertFlows conn marketId flows =
  executeMany
    conn
    "INSERT INTO trade_flows \
    \(market_id, stock_code, buy_small, buy_medium, buy_large, buy_block, \
    \sell_small, sell_medium, sell_large, sell_block) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code) DO UPDATE SET \
    \buy_small = excluded.buy_small, buy_medium = excluded.buy_medium, \
    \buy_large = excluded.buy_large, buy_block = excluded.buy_block, \
    \sell_small = excluded.sell_small, sell_medium = excluded.sell_medium, \
    \sell_large = excluded.sell_large, sell_block = excluded.sell_block"
    [ [toField (marketKey marketId), toField code] <> flowFields flow
    | (code, flow) <- Map.toList flows
    ]
  where
    flowFields flow =
      let (b0, b1, b2, b3) = flowBuy flow
          (s0, s1, s2, s3) = flowSell flow
       in map toField [b0, b1, b2, b3, s0, s1, s2, s3]

insertPulse :: Connection -> MarketId -> Int -> PulseRecord -> IO ()
insertPulse conn marketId sessionNo pulse = do
  let breadth = pulseRecordBreadth pulse
  execute
    conn
    "INSERT INTO market_pulses \
    \(market_id, session_no, pulse, clock, composite, breadth_up, breadth_down, breadth_flat, \
    \updates_per_sec) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
    ( marketKey marketId
    , sessionNo
    , pulseRecordNo pulse
    , pulseRecordClock pulse
    , pulseRecordComposite pulse
    , breadthUp breadth
    , breadthDown breadth
    , breadthFlat breadth
    , pulseRecordUpdatesPerSec pulse
    )
  executeMany
    conn
    "INSERT INTO sector_means (market_id, session_no, pulse, sector, change) \
    \VALUES (?, ?, ?, ?, ?)"
    [ (marketKey marketId, sessionNo, pulseRecordNo pulse, sectorMeanId s, sectorMeanChange s)
    | s <- pulseRecordSectors pulse
    ]

recordSessionClose :: Connection -> MarketId -> T.Text -> Int -> SessionClose -> IO ()
recordSessionClose conn marketId now openedSessionNo closed = do
  insertDailyCandles
    conn
    marketId
    [(code, closedSessionDayIndex closed, c) | (code, c) <- closedDailyCandles closed]
  execute
    conn
    "UPDATE market_sessions SET closed_at = ? WHERE market_id = ? AND session_no = ?"
    (now, marketKey marketId, closedSessionNo closed)
  execute
    conn
    "INSERT INTO market_sessions (market_id, session_no, opened_at) VALUES (?, ?, ?)"
    (marketKey marketId, openedSessionNo, now)

loadMarketOf :: Connection -> MarketId -> IO (Maybe StoredMarket)
loadMarketOf conn marketId =
  loadStateRow conn marketId >>= traverse (loadStoredMarket conn marketId)

loadStoredMarket :: Connection -> MarketId -> StateRow -> IO StoredMarket
loadStoredMarket conn marketId row = do
  checkpoint <- orCorrupt (checkpointFromRow row)
  let sessionNo = checkpointSessionNo checkpoint
  stocks <- loadStocks conn marketId sessionNo
  flowRows <-
    query
      conn
      "SELECT stock_code, buy_small, buy_medium, buy_large, buy_block, \
      \sell_small, sell_medium, sell_large, sell_block \
      \FROM trade_flows WHERE market_id = ?"
      (Only (marketKey marketId))
  recentTrades <- traverse (loadRecentTrades conn marketId sessionNo . stockCode) stocks
  pure
    StoredMarket
      { storedCheckpoint = checkpoint
      , storedActivity = stateActivity row
      , storedStocks = stocks
      , storedRecentTrades = Map.fromList (zip (map stockCode stocks) recentTrades)
      , storedFlows = Map.fromList [entry | FlowRow entry <- flowRows]
      }
