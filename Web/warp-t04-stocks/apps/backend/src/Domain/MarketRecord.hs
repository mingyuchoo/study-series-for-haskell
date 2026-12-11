module Domain.MarketRecord
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , PulseRecord (..)
  , QuoteRecord (..)
  , StoredMarket (..)
  , absoluteDayIndex
  , checkpointOf
  , closedSessionDayIndex
  , daysAgoAt
  , isSnapshotBatch
  , quoteRecordOf
  , restoreMarket
  , toStoredMarket
  , toWriteBatch
  ) where

import Data.Bits (xor)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as VU
import Data.Word (Word32)

import Domain.MarketTypes
  ( Breadth
  , Candle
  , MarketId
  , OrderBook
  , PulseDelta (..)
  , Quote
  , SectorMean
  , SessionClose (..)
  , Stock (..)
  , StockMicro (..)
  , TickDelta (..)
  , Trade
  , TradeFlow (..)
  )
import Domain.Random (RngState (..), mkRng)
import Domain.Session (dailyHistoryWindow)
import Domain.Simulation (MarketState (..), listOrderedStocks, rebuildMicro)

data MarketCheckpoint = MarketCheckpoint
  { checkpointSessionNo :: !Int
  , checkpointClock :: !Int
  , checkpointTicks :: !Int
  , checkpointPulse :: !Int
  , checkpointComposite :: !Double
  , checkpointLastMean :: !Double
  , checkpointBreadth :: !Breadth
  , checkpointSectors :: ![SectorMean]
  , checkpointOthers :: !(VU.Vector Double)
  , checkpointTradeId :: !Int
  , checkpointRng :: !Word32
  , checkpointUpdatesInSecond :: !Int
  }
  deriving stock (Eq, Show)

data QuoteRecord = QuoteRecord
  { quoteRecordCode :: !T.Text
  , quoteRecordAnchor :: !Double
  , quoteRecordQuote :: !Quote
  }
  deriving stock (Eq, Show)

data PulseRecord = PulseRecord
  { pulseRecordNo :: !Int
  , pulseRecordClock :: !Int
  , pulseRecordComposite :: !Double
  , pulseRecordBreadth :: !Breadth
  , pulseRecordSectors :: ![SectorMean]
  , pulseRecordUpdatesPerSec :: !Int
  }
  deriving stock (Eq, Show)

data MarketWriteBatch = MarketWriteBatch
  { batchMarketId :: !MarketId
  , batchCheckpoint :: !MarketCheckpoint
  , batchTickSessionNo :: !Int
  , batchQuotes :: ![QuoteRecord]
  , batchMinuteCandles :: ![(T.Text, Candle)]
  , batchTrades :: ![Trade]
  , batchBooks :: !(Map.Map T.Text OrderBook)
  , batchFlows :: !(Map.Map T.Text TradeFlow)
  , batchPulse :: !(Maybe PulseRecord)
  , batchSessionClose :: !(Maybe SessionClose)
  }
  deriving stock (Eq, Show)

data StoredMarket = StoredMarket
  { storedCheckpoint :: !MarketCheckpoint
  , storedRunning :: !Bool
  , storedStocks :: ![Stock]
  , storedRecentTrades :: !(Map.Map T.Text [Trade])
  , storedFlows :: !(Map.Map T.Text TradeFlow)
  }
  deriving stock (Eq, Show)

checkpointOf :: MarketState -> MarketCheckpoint
checkpointOf st =
  MarketCheckpoint
    { checkpointSessionNo = marketSessionNo st
    , checkpointClock = marketClock st
    , checkpointTicks = marketTicks st
    , checkpointPulse = marketPulse st
    , checkpointComposite = marketComposite st
    , checkpointLastMean = marketLastMean st
    , checkpointBreadth = marketBreadth st
    , checkpointSectors = marketSectors st
    , checkpointOthers = marketOthers st
    , checkpointTradeId = marketTradeId st
    , checkpointRng = rngWord (marketRng st)
    , checkpointUpdatesInSecond = marketUpdatesInSecond st
    }
  where
    rngWord (RngState w) = w

toWriteBatch :: MarketId -> MarketState -> TickDelta -> MarketWriteBatch
toWriteBatch marketId st delta =
  MarketWriteBatch
    { batchMarketId = marketId
    , batchCheckpoint = checkpointOf st
    , batchTickSessionNo = maybe (marketSessionNo st) closedSessionNo sessionClose
    , batchQuotes = quotes
    , batchMinuteCandles = [(code, candle) | (code, _, candle) <- deltaQuotes delta]
    , batchTrades = deltaNewTrades delta
    , batchBooks = snapshotOf microBook
    , batchFlows = snapshotOf microFlow
    , batchPulse = pulseRecordOf delta <$> deltaPulse delta
    , batchSessionClose = sessionClose
    }
  where
    sessionClose = deltaSessionClose delta
    isSnapshotTick = isJust (deltaPulse delta) || isJust sessionClose
    snapshotOf :: (StockMicro -> a) -> Map.Map T.Text a
    snapshotOf field
      | isSnapshotTick = Map.map field (marketMicro st)
      | otherwise = Map.empty
    quotes
      | isJust sessionClose = map quoteRecordOf (listOrderedStocks st)
      | otherwise =
          [ quoteRecordOf stock
          | (code, _, _) <- deltaQuotes delta
          , Just stock <- [Map.lookup code (marketStocks st)]
          ]

quoteRecordOf :: Stock -> QuoteRecord
quoteRecordOf stock =
  QuoteRecord
    { quoteRecordCode = stockCode stock
    , quoteRecordAnchor = stockAnchor stock
    , quoteRecordQuote = stockQuote stock
    }

isSnapshotBatch :: MarketWriteBatch -> Bool
isSnapshotBatch batch = isJust (batchPulse batch) || isJust (batchSessionClose batch)

pulseRecordOf :: TickDelta -> PulseDelta -> PulseRecord
pulseRecordOf delta pulse =
  PulseRecord
    { pulseRecordNo = pulseCount pulse
    , pulseRecordClock = deltaClock delta
    , pulseRecordComposite = deltaComposite delta
    , pulseRecordBreadth = pulseBreadth pulse
    , pulseRecordSectors = pulseSectors pulse
    , pulseRecordUpdatesPerSec = pulseUpdatesPerSec pulse
    }

toStoredMarket :: Bool -> MarketState -> StoredMarket
toStoredMarket running st =
  StoredMarket
    { storedCheckpoint = checkpointOf st
    , storedRunning = running
    , storedStocks = listOrderedStocks st
    , storedRecentTrades = Map.map microTrades (marketMicro st)
    , storedFlows = Map.map microFlow (marketMicro st)
    }

restoreMarket :: StoredMarket -> MarketState
restoreMarket stored =
  MarketState
    { marketStocks = Map.fromList [(stockCode s, s) | s <- stocks]
    , marketMicro = rebuildMicros stored (mkRng (checkpointRng cp `xor` bookRebuildSalt))
    , marketOrder = map stockCode stocks
    , marketSessionNo = checkpointSessionNo cp
    , marketClock = checkpointClock cp
    , marketTicks = checkpointTicks cp
    , marketPulse = checkpointPulse cp
    , marketComposite = checkpointComposite cp
    , marketOthers = checkpointOthers cp
    , marketLastMean = checkpointLastMean cp
    , marketBreadth = checkpointBreadth cp
    , marketSectors = checkpointSectors cp
    , marketTradeId = checkpointTradeId cp
    , marketRng = mkRng (checkpointRng cp)
    , marketUpdatesInSecond = checkpointUpdatesInSecond cp
    }
  where
    cp = storedCheckpoint stored
    stocks = storedStocks stored

bookRebuildSalt :: Word32
bookRebuildSalt = 0x9e3779b9

rebuildMicros :: StoredMarket -> RngState -> Map.Map T.Text StockMicro
rebuildMicros stored rngInit =
  fst (foldl' rebuildOne (Map.empty, rngInit) (storedStocks stored))
  where
    rebuildOne (acc, rng0) stock =
      let code = stockCode stock
          flow = fromMaybe emptyFlow (Map.lookup code (storedFlows stored))
          trades = Map.findWithDefault [] code (storedRecentTrades stored)
          (micro, rng1) = rebuildMicro stock flow trades rng0
       in (Map.insert code micro acc, rng1)
    emptyFlow = TradeFlow (0, 0, 0, 0) (0, 0, 0, 0)

absoluteDayIndex :: Int -> Int -> Int
absoluteDayIndex sessionNo daysAgo = dailyHistoryWindow + sessionNo - daysAgo

daysAgoAt :: Int -> Int -> Int
daysAgoAt sessionNo dayIndex = dailyHistoryWindow + sessionNo - dayIndex

closedSessionDayIndex :: SessionClose -> Int
closedSessionDayIndex closed = dailyHistoryWindow + closedSessionNo closed
