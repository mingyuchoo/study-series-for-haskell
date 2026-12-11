{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE OverloadedStrings #-}

module Domain.MarketTypes
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketId (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , Sector (..)
  , SectorMean (..)
  , SessionClose (..)
  , Stock (..)
  , StockMicro (..)
  , StockSpec (..)
  , TickDelta (..)
  , Trade (..)
  , TradeFlow (..)
  , allSectors
  , blockThreshold
  , bookLevels
  , buyingPower
  , closeSeconds
  , indexBase
  , openSeconds
  , quotePercent
  , roundToTick
  , sectorFromId
  , sectorId
  , sectorLabel
  , sessionMinutes
  , startSeconds
  , stockListing
  , tapeLimit
  , tickMs
  , ticksPerSecond
  , totalIssues
  ) where

import Control.DeepSeq (NFData)

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Sequence qualified as Seq
import Data.Text qualified as T

import GHC.Generics (Generic)

tickMs :: Int
tickMs = 50

ticksPerSecond :: Int
ticksPerSecond = 20

openSeconds :: Int
openSeconds = 9 * 3600 + 30 * 60

closeSeconds :: Int
closeSeconds = 16 * 3600

startSeconds :: Int
startSeconds = 10 * 3600 + 12 * 60

sessionMinutes :: Int
sessionMinutes = (closeSeconds - openSeconds) `div` 60

bookLevels :: Int
bookLevels = 10

tapeLimit :: Int
tapeLimit = 40

blockThreshold :: Int
blockThreshold = 8000

indexBase :: Double
indexBase = 4120.55

totalIssues :: Int
totalIssues = 160

buyingPower :: Double
buyingPower = 250000.0

newtype MarketId = MarketId Int
  deriving stock (Eq, Ord, Show)

data Sector
  = Tech
  | Health
  | Finance
  | Consumer
  | Industry
  | Energy
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

allSectors :: [Sector]
allSectors = [Tech, Health, Finance, Consumer, Industry, Energy]

sectorId :: Sector -> T.Text
sectorId Tech = "tech"
sectorId Health = "health"
sectorId Finance = "finance"
sectorId Consumer = "consumer"
sectorId Industry = "industry"
sectorId Energy = "energy"

sectorFromId :: T.Text -> Maybe Sector
sectorFromId code = lookup code [(sectorId sector, sector) | sector <- allSectors]

sectorLabel :: Sector -> T.Text
sectorLabel Tech = "Technology"
sectorLabel Health = "Health"
sectorLabel Finance = "Finance"
sectorLabel Consumer = "Consumer"
sectorLabel Industry = "Industrials"
sectorLabel Energy = "Energy"

data StockSpec = StockSpec
  { specCode :: !T.Text
  , specName :: !T.Text
  , specSector :: !Sector
  , specPrevClose :: !Double
  , specSigma :: !Double
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

stockListing :: [StockSpec]
stockListing =
  [ StockSpec "ORBX" "Orbex Freight" Industry 48.2 0.0009
  , StockSpec "KLPW" "Kelpwise Foods" Consumer 21.35 0.0007
  , StockSpec "VLTG" "Voltgrid Energy" Energy 112.6 0.0011
  , StockSpec "LUMO" "Lumora Optics" Tech 236.4 0.0014
  , StockSpec "BRXH" "Brixhill Homes" Consumer 67.9 0.0008
  , StockSpec "QBFG" "Qubit Forge" Tech 18.42 0.0022
  , StockSpec "FRNH" "Fernhollow Pharma" Health 91.05 0.0012
  , StockSpec "HLRB" "Halo Robotics" Tech 154.8 0.0016
  , StockSpec "MNTP" "Mintpath Payments" Finance 73.15 0.0013
  , StockSpec "CRGM" "Cragmoor Mining" Energy 33.6 0.0015
  , StockSpec "TDWS" "Tidewell Shipping" Industry 26.9 0.001
  , StockSpec "NVSM" "Novasem Devices" Tech 412.3 0.0018
  , StockSpec "PLMR" "Palmara Resorts" Consumer 58.75 0.0009
  , StockSpec "STRK" "Starkline Rail" Industry 84.4 0.0007
  , StockSpec "GLDW" "Goldwing Air" Industry 15.62 0.0017
  , StockSpec "BKSY" "Bookshy Media" Consumer 39.1 0.0012
  , StockSpec "CLDP" "Cloudpine Software" Tech 288.0 0.0015
  , StockSpec "RVNB" "Ravenbrook Bank" Finance 46.85 0.0006
  , StockSpec "SPRT" "Sprout Grocers" Consumer 12.04 0.0011
  , StockSpec "ZNTH" "Zenith Biolabs" Health 64.3 0.0025
  , StockSpec "HRBR" "Harborline Water" Energy 29.75 0.0005
  , StockSpec "FLKS" "Flakestone Snacks" Consumer 8.66 0.0014
  ]

data Quote = Quote
  { quoteLast :: !Double
  , quoteOpen :: !Double
  , quoteHigh :: !Double
  , quoteLow :: !Double
  , quotePrevClose :: !Double
  , quoteVolume :: !Int
  , quoteTurnover :: !Double
  , quoteDir :: !Int
  , quoteChangedAt :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Candle = Candle
  { candleT :: !Int
  , candleO :: !Double
  , candleH :: !Double
  , candleL :: !Double
  , candleC :: !Double
  , candleV :: !Int
  , candleA :: !Double
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data BookLevel = BookLevel
  { levelPrice :: !Double
  , levelSize :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data OrderBook = OrderBook
  { bookBids :: ![BookLevel]
  , bookAsks :: ![BookLevel]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Trade = Trade
  { tradeId :: !Int
  , tradeCode :: !T.Text
  , tradeT :: !Int
  , tradePrice :: !Double
  , tradeSize :: !Int
  , tradeSide :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data TradeFlow = TradeFlow
  { flowBuy :: !(Int, Int, Int, Int)
  , flowSell :: !(Int, Int, Int, Int)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data StockMicro = StockMicro
  { microDepth :: !(IntMap.IntMap Double)
  , microTargets :: !(IntMap.IntMap Double)
  , microBook :: !OrderBook
  , microTrades :: ![Trade]
  , microFlow :: !TradeFlow
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Breadth = Breadth
  { breadthUp :: !Int
  , breadthDown :: !Int
  , breadthFlat :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data SectorMean = SectorMean
  { sectorMeanId :: !T.Text
  , sectorMeanLabel :: !T.Text
  , sectorMeanChange :: !Double
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Stock = Stock
  { stockCode :: !T.Text
  , stockName :: !T.Text
  , stockSector :: !Sector
  , stockTick :: !Double
  , stockSigma :: !Double
  , stockAnchor :: !Double
  , stockQuote :: !Quote
  , stockMinutes :: !(Seq.Seq Candle)
  , stockDays :: ![Candle]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data PulseDelta = PulseDelta
  { pulseCount :: !Int
  , pulseBreadth :: !Breadth
  , pulseSectors :: ![SectorMean]
  , pulseFlows :: !(Map.Map T.Text TradeFlow)
  , pulseUpdatesPerSec :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data SessionClose = SessionClose
  { closedSessionNo :: !Int
  , closedDailyCandles :: ![(T.Text, Candle)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data TickDelta = TickDelta
  { deltaClock :: !Int
  , deltaTicks :: !Int
  , deltaComposite :: !Double
  , deltaQuotes :: ![(T.Text, Quote, Candle)]
  , deltaBooks :: !(Map.Map T.Text OrderBook)
  , deltaNewTrades :: ![Trade]
  , deltaPulse :: !(Maybe PulseDelta)
  , deltaSessionClose :: !(Maybe SessionClose)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

roundToTick :: Double -> Double -> Double
roundToTick val tick =
  max tick (fromIntegral (round (val / tick) :: Integer) * tick)

quotePercent :: Quote -> Double
quotePercent q =
  ((quoteLast q - quotePrevClose q) / quotePrevClose q) * 100.0
