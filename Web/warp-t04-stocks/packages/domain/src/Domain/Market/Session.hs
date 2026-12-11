module Domain.Market.Session
  ( dailyHistoryWindow
  , isSessionOver
  , openNextSession
  , rollDailyHistory
  , sessionDailyCandle
  ) where

import Data.Sequence qualified as Seq

import Domain.Market.Random (RngState, nextGauss)
import Domain.Market.Types
  ( Candle (..)
  , Quote (..)
  , Stock (..)
  , closeSeconds
  , roundToTick
  )

dailyHistoryWindow :: Int
dailyHistoryWindow = 120

isSessionOver :: Int -> Bool
isSessionOver clock = clock >= closeSeconds

sessionDailyCandle :: Stock -> Candle
sessionDailyCandle stock =
  Candle
    { candleT = 1
    , candleO = quoteOpen q
    , candleH = quoteHigh q
    , candleL = quoteLow q
    , candleC = quoteLast q
    , candleV = quoteVolume q
    , candleA = averagePrice
    }
  where
    q = stockQuote stock
    averagePrice
      | quoteVolume q > 0 = quoteTurnover q / fromIntegral (quoteVolume q)
      | otherwise = quoteLast q

rollDailyHistory :: Candle -> [Candle] -> [Candle]
rollDailyHistory yesterday days =
  keepLast dailyHistoryWindow (map oneDayOlder days <> [yesterday {candleT = 1}])
  where
    oneDayOlder c = c {candleT = candleT c + 1}
    keepLast n xs = drop (length xs - n) xs

openNextSession :: Stock -> RngState -> (Stock, Candle, RngState)
openNextSession stock rng0 =
  let daily = sessionDailyCandle stock
      prevClose = candleC daily
      (gap, rng1) = nextGauss rng0
      openPrice = roundToTick (prevClose * (1.0 + gap * stockSigma stock * 4.0)) (stockTick stock)
      openingQuote =
        Quote
          { quoteLast = openPrice
          , quoteOpen = openPrice
          , quoteHigh = openPrice
          , quoteLow = openPrice
          , quotePrevClose = prevClose
          , quoteVolume = 0
          , quoteTurnover = 0.0
          , quoteDir = 0
          , quoteChangedAt = -1
          }
      nextStock =
        stock
          { stockAnchor = prevClose
          , stockQuote = openingQuote
          , stockMinutes = Seq.empty
          , stockDays = rollDailyHistory daily (stockDays stock)
          }
   in (nextStock, daily, rng1)
