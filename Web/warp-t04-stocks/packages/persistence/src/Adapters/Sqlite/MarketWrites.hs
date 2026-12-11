{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketWrites
  ( EncodedBatch (..)
  , RowSet (..)
  , dailyCandleRowSet
  , encodeBatch
  , flowRowSet
  , forceEncodedBatch
  , minuteCandleRowSet
  , quoteRowSet
  , tradeRowSet
  ) where

import Control.Exception (evaluate)

import Data.Foldable (traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (maybeToList)
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as VU

import Database.SQLite.Simple (Query, SQLData)
import Database.SQLite.Simple.ToField (ToField (..))

import Domain.Market.Record
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , PulseRecord (..)
  , QuoteRecord (..)
  , closedSessionDayIndex
  , isSnapshotBatch
  )
import Domain.Market.Types
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketId
  , OrderBook (..)
  , Quote (..)
  , SectorMean (..)
  , SessionClose (..)
  , Trade (..)
  , TradeFlow (..)
  )

import Adapters.Sqlite.MarketRows (encodeJsonText, encodeSectors, marketKey)

data RowSet = RowSet
  { rowSetSql :: !Query
  , rowSetRows :: ![[SQLData]]
  }

data EncodedBatch = EncodedBatch
  { encodedCheckpoint :: !RowSet
  , encodedRowSets :: ![RowSet]
  }

forceEncodedBatch :: EncodedBatch -> IO EncodedBatch
forceEncodedBatch batch = do
  forceRowSet (encodedCheckpoint batch)
  traverse_ forceRowSet (encodedRowSets batch)
  pure batch
  where
    forceRowSet = traverse_ (traverse_ evaluate) . rowSetRows

encodeBatch :: T.Text -> MarketWriteBatch -> EncodedBatch
encodeBatch now batch =
  EncodedBatch
    { encodedCheckpoint = checkpointRowSet marketId now checkpoint
    , encodedRowSets =
        filter
          (not . null . rowSetRows)
          ( [aggregatesRowSet marketId checkpoint | isSnapshotBatch batch]
              <> [ quoteRowSet marketId ticks (batchQuotes batch)
                 , minuteCandleRowSet marketId tickSession (batchMinuteCandles batch)
                 , tradeRowSet marketId tickSession (batchTrades batch)
                 , bookRowSet marketId ticks (batchBooks batch)
                 , flowRowSet marketId (batchFlows batch)
                 ]
              <> concatMap (pulseRowSets marketId tickSession) (maybeToList (batchPulse batch))
              <> concatMap
                (sessionCloseRowSets marketId now (checkpointSessionNo checkpoint))
                (maybeToList (batchSessionClose batch))
          )
    }
  where
    marketId = batchMarketId batch
    checkpoint = batchCheckpoint batch
    ticks = checkpointTicks checkpoint
    tickSession = batchTickSessionNo batch

checkpointRowSet :: MarketId -> T.Text -> MarketCheckpoint -> RowSet
checkpointRowSet marketId now cp =
  RowSet
    "UPDATE market_state SET \
    \session_no = ?, clock = ?, ticks = ?, pulse = ?, composite = ?, last_mean = ?, \
    \trade_id = ?, rng_state = ?, updates_in_second = ?, updated_at = ? \
    \WHERE market_id = ?"
    [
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
    ]

aggregatesRowSet :: MarketId -> MarketCheckpoint -> RowSet
aggregatesRowSet marketId cp =
  RowSet
    "UPDATE market_state SET \
    \breadth_up = ?, breadth_down = ?, breadth_flat = ?, sectors = ?, others = ? \
    \WHERE market_id = ?"
    [
      [ toField (breadthUp (checkpointBreadth cp))
      , toField (breadthDown (checkpointBreadth cp))
      , toField (breadthFlat (checkpointBreadth cp))
      , toField (encodeSectors (checkpointSectors cp))
      , toField (encodeJsonText (VU.toList (checkpointOthers cp)))
      , toField (marketKey marketId)
      ]
    ]

quoteRowSet :: MarketId -> Int -> [QuoteRecord] -> RowSet
quoteRowSet marketId ticks records =
  RowSet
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

minuteCandleRowSet :: MarketId -> Int -> [(T.Text, Candle)] -> RowSet
minuteCandleRowSet marketId sessionNo candles =
  RowSet
    "INSERT INTO candles_minute (market_id, stock_code, session_no, t, o, h, l, c, v, a) \
    \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code, session_no, t) DO UPDATE SET \
    \o = excluded.o, h = excluded.h, l = excluded.l, c = excluded.c, \
    \v = excluded.v, a = excluded.a"
    [ [toField (marketKey marketId), toField code, toField sessionNo] <> candleFields c
    | (code, c) <- candles
    ]

dailyCandleRowSet :: MarketId -> [(T.Text, Int, Candle)] -> RowSet
dailyCandleRowSet marketId candles =
  RowSet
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

tradeRowSet :: MarketId -> Int -> [Trade] -> RowSet
tradeRowSet marketId sessionNo trades =
  RowSet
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

bookRowSet :: MarketId -> Int -> Map.Map T.Text OrderBook -> RowSet
bookRowSet marketId ticks books =
  RowSet
    "INSERT INTO order_book_snapshots (market_id, stock_code, ticks, bids, asks) \
    \VALUES (?, ?, ?, ?, ?) \
    \ON CONFLICT (market_id, stock_code) DO UPDATE SET \
    \ticks = excluded.ticks, bids = excluded.bids, asks = excluded.asks"
    [ [ toField (marketKey marketId)
      , toField code
      , toField ticks
      , toField (encodeLevels (bookBids book))
      , toField (encodeLevels (bookAsks book))
      ]
    | (code, book) <- Map.toList books
    ]
  where
    encodeLevels levels = encodeJsonText [(levelPrice l, levelSize l) | l <- levels]

flowRowSet :: MarketId -> Map.Map T.Text TradeFlow -> RowSet
flowRowSet marketId flows =
  RowSet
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

pulseRowSets :: MarketId -> Int -> PulseRecord -> [RowSet]
pulseRowSets marketId sessionNo pulse =
  [ RowSet
      "INSERT INTO market_pulses \
      \(market_id, session_no, pulse, clock, composite, breadth_up, breadth_down, \
      \breadth_flat, updates_per_sec) \
      \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
      [
        [ toField (marketKey marketId)
        , toField sessionNo
        , toField (pulseRecordNo pulse)
        , toField (pulseRecordClock pulse)
        , toField (pulseRecordComposite pulse)
        , toField (breadthUp breadth)
        , toField (breadthDown breadth)
        , toField (breadthFlat breadth)
        , toField (pulseRecordUpdatesPerSec pulse)
        ]
      ]
  , RowSet
      "INSERT INTO sector_means (market_id, session_no, pulse, sector, change) \
      \VALUES (?, ?, ?, ?, ?)"
      [ [ toField (marketKey marketId)
        , toField sessionNo
        , toField (pulseRecordNo pulse)
        , toField (sectorMeanId s)
        , toField (sectorMeanChange s)
        ]
      | s <- pulseRecordSectors pulse
      ]
  ]
  where
    breadth = pulseRecordBreadth pulse

sessionCloseRowSets :: MarketId -> T.Text -> Int -> SessionClose -> [RowSet]
sessionCloseRowSets marketId now openedSessionNo closed =
  [ dailyCandleRowSet
      marketId
      [(code, closedSessionDayIndex closed, c) | (code, c) <- closedDailyCandles closed]
  , RowSet
      "UPDATE market_sessions SET closed_at = ? WHERE market_id = ? AND session_no = ?"
      [[toField now, toField (marketKey marketId), toField (closedSessionNo closed)]]
  , RowSet
      "INSERT INTO market_sessions (market_id, session_no, opened_at) VALUES (?, ?, ?)"
      [[toField (marketKey marketId), toField openedSessionNo, toField now]]
  ]
