{-# LANGUAGE OverloadedStrings #-}

module Domain.Market.Query
  ( CandleInterval (..)
  , CandleQuery (..)
  , FocusView (..)
  , LimitPolicy (..)
  , MarketSnapshot (..)
  , QueryError (..)
  , QueryFailure (..)
  , SessionSummary (..)
  , StockHistory (..)
  , StockSnapshot (..)
  , buildCandleQuery
  , candleLimitPolicy
  , clampLimit
  , normalizeStockCode
  , parseInterval
  , parseOptionalInt
  , pulseLimitPolicy
  , stockSnapshotOf
  , tradeLimitPolicy
  ) where

import Data.Char (isAsciiUpper, isDigit)
import Data.Sequence qualified as Seq
import Data.Text qualified as T
import Text.Read (readMaybe)

import Domain.Market.Types
  ( Breadth
  , Candle
  , MarketActivity
  , OrderBook
  , Quote
  , Sector
  , SectorMean
  , Stock (..)
  , Trade
  , TradeFlow
  )

data CandleInterval
  = MinuteCandles
  | DailyCandles
  deriving stock (Eq, Show)

data QueryError
  = UnknownInterval !T.Text
  | InvalidStockCode !T.Text
  | InvalidNumber !T.Text !T.Text
  deriving stock (Eq, Show)

data QueryFailure
  = QueryRejected !QueryError
  | QueryNotFound
  deriving stock (Eq, Show)

data LimitPolicy = LimitPolicy
  { limitDefault :: !Int
  , limitMax :: !Int
  }
  deriving stock (Eq, Show)

data CandleQuery
  = MinuteQuery
      { minuteSession :: !(Maybe Int)
      , minuteLimit :: !Int
      }
  | DailyQuery
      { dailyOlderThanDaysAgo :: !Int
      , dailyLimit :: !Int
      }
  deriving stock (Eq, Show)

data StockSnapshot = StockSnapshot
  { stockSnapshotCode :: !T.Text
  , stockSnapshotName :: !T.Text
  , stockSnapshotSector :: !Sector
  , stockSnapshotTick :: !Double
  , stockSnapshotQuote :: !Quote
  , stockSnapshotMinutes :: !(Seq.Seq Candle)
  }
  deriving stock (Eq, Show)

stockSnapshotOf :: Stock -> StockSnapshot
stockSnapshotOf stock =
  StockSnapshot
    { stockSnapshotCode = stockCode stock
    , stockSnapshotName = stockName stock
    , stockSnapshotSector = stockSector stock
    , stockSnapshotTick = stockTick stock
    , stockSnapshotQuote = stockQuote stock
    , stockSnapshotMinutes = stockMinutes stock
    }

data MarketSnapshot = MarketSnapshot
  { snapshotSessionNo :: !Int
  , snapshotClock :: !Int
  , snapshotTicks :: !Int
  , snapshotActivity :: !MarketActivity
  , snapshotComposite :: !Double
  , snapshotBreadth :: !Breadth
  , snapshotSectors :: ![SectorMean]
  , snapshotStocks :: ![StockSnapshot]
  }
  deriving stock (Eq, Show)

data StockHistory = StockHistory
  { historyCode :: !T.Text
  , historyDays :: ![Candle]
  , historyMinutes :: ![Candle]
  }
  deriving stock (Eq, Show)

data FocusView = FocusView
  { focusCode :: !T.Text
  , focusBook :: !(Maybe OrderBook)
  , focusFlow :: !(Maybe TradeFlow)
  , focusTrades :: ![Trade]
  }
  deriving stock (Eq, Show)

data SessionSummary = SessionSummary
  { summarySessionNo :: !Int
  , summaryDayIndex :: !Int
  , summaryOpenedAt :: !T.Text
  , summaryClosedAt :: !(Maybe T.Text)
  }
  deriving stock (Eq, Show)

candleLimitPolicy :: LimitPolicy
candleLimitPolicy = LimitPolicy {limitDefault = 400, limitMax = 2000}

tradeLimitPolicy :: LimitPolicy
tradeLimitPolicy = LimitPolicy {limitDefault = 40, limitMax = 500}

pulseLimitPolicy :: LimitPolicy
pulseLimitPolicy = LimitPolicy {limitDefault = 300, limitMax = 3600}

parseInterval :: T.Text -> Either QueryError CandleInterval
parseInterval raw =
  case T.toLower (T.strip raw) of
    "1m" -> Right MinuteCandles
    "1d" -> Right DailyCandles
    _ -> Left (UnknownInterval raw)

clampLimit :: LimitPolicy -> Maybe Int -> Int
clampLimit policy =
  maybe (limitDefault policy) (max 1 . min (limitMax policy))

buildCandleQuery
  :: T.Text -> Maybe Int -> Maybe Int -> Maybe Int -> Either QueryError CandleQuery
buildCandleQuery rawInterval session before limit = do
  interval <- parseInterval rawInterval
  let clamped = clampLimit candleLimitPolicy limit
  pure $ case interval of
    MinuteCandles -> MinuteQuery {minuteSession = max 1 <$> session, minuteLimit = clamped}
    DailyCandles -> DailyQuery {dailyOlderThanDaysAgo = maybe 0 (max 0) before, dailyLimit = clamped}

normalizeStockCode :: T.Text -> Either QueryError T.Text
normalizeStockCode raw
  | validLength && T.all isCodeChar code = Right code
  | otherwise = Left (InvalidStockCode raw)
  where
    code = T.toUpper (T.strip raw)
    validLength = T.length code >= 1 && T.length code <= 8
    isCodeChar c = isAsciiUpper c || isDigit c

parseOptionalInt :: T.Text -> Maybe T.Text -> Either QueryError (Maybe Int)
parseOptionalInt name =
  traverse
    (\raw -> maybe (Left (InvalidNumber name raw)) Right (readMaybe (T.unpack (T.strip raw))))
