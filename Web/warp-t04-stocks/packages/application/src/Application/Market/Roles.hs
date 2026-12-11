module Application.Market.Roles
  ( FeedEvent (..)
  , MarketArchive (..)
  , MarketFeed (..)
  , MarketReader (..)
  , MarketRuntime (..)
  , MarketViewing (..)
  , SaveOutcome (..)
  , SeedSource (..)
  , Viewer (..)
  , ViewerSignal (..)
  ) where

import Data.Text qualified as T
import Data.Word (Word32)

import Domain.Market.Access (MarketOwner)
import Domain.Market.Event (MarketEvent)
import Domain.Market.Query
  ( CandleQuery
  , FocusView
  , MarketSnapshot
  , SessionSummary
  , StockHistory
  )
import Domain.Market.Record (MarketWriteBatch, PulseRecord, StoredMarket)
import Domain.Market.Simulation (MarketState)
import Domain.Market.Types (Candle, MarketActivity, MarketId, Trade)

data SaveOutcome
  = BatchSaved
  | MarketMissing
  deriving stock (Eq, Show)

data MarketArchive = MarketArchive
  { findMarket :: MarketOwner -> IO (Maybe MarketId)
  , createMarket :: MarketOwner -> StoredMarket -> IO MarketId
  , loadMarket :: MarketId -> IO (Maybe StoredMarket)
  , saveBatch :: MarketWriteBatch -> IO SaveOutcome
  , saveActivity :: MarketId -> MarketActivity -> IO ()
  }

data MarketReader = MarketReader
  { readSnapshot :: MarketId -> IO (Maybe MarketSnapshot)
  , readStockHistory :: MarketId -> T.Text -> IO (Maybe StockHistory)
  , readCandles :: MarketId -> T.Text -> CandleQuery -> IO (Maybe [Candle])
  , readTrades :: MarketId -> T.Text -> Maybe Int -> Int -> IO (Maybe [Trade])
  , readFocus :: MarketId -> T.Text -> IO (Maybe FocusView)
  , readPulses :: MarketId -> Maybe Int -> Int -> IO (Maybe [PulseRecord])
  , readSessions :: MarketId -> IO (Maybe [SessionSummary])
  }

newtype MarketFeed = MarketFeed
  { publishEvent :: MarketId -> MarketEvent -> IO ()
  }

newtype MarketRuntime = MarketRuntime
  { requestActivity :: MarketId -> MarketActivity -> IO ()
  }

newtype SeedSource = SeedSource
  { nextSeed :: IO Word32
  }

data FeedEvent
  = MarketEventPublished !MarketEvent
  | TickCostMeasured !Double
  deriving stock (Show)

data ViewerSignal
  = SignalEvent !FeedEvent
  | SignalFocus !(Maybe T.Text)
  | SignalResync !MarketState !MarketActivity
  | SignalClosed
  deriving stock (Show)

data Viewer = Viewer
  { viewerId :: !T.Text
  , viewerInitialFocus :: !(Maybe T.Text)
  , awaitSnapshot :: IO (Maybe (MarketState, MarketActivity))
  , awaitSignal :: IO ViewerSignal
  }

data MarketViewing = MarketViewing
  { watchMarket :: forall a. MarketId -> Maybe T.Text -> (Viewer -> IO a) -> IO a
  , refocusViewer :: MarketId -> T.Text -> Maybe T.Text -> IO Bool
  }
