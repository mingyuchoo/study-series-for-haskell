module Application.Market.Query
  ( CandleRequest (..)
  , MarketQueryService (..)
  , mkMarketQueryService
  ) where

import Data.Text qualified as T

import Application.Market.Roles (MarketReader (..))

import Domain.Market.Query
  ( CandleQuery
  , FocusView
  , MarketSnapshot
  , QueryError
  , QueryFailure (..)
  , SessionSummary
  , StockHistory
  , buildCandleQuery
  , clampLimit
  , normalizeStockCode
  , pulseLimitPolicy
  , tradeLimitPolicy
  )
import Domain.Market.Record (PulseRecord)
import Domain.Market.Types (Candle, MarketId, Trade)

data CandleRequest = CandleRequest
  { requestInterval :: !T.Text
  , requestSession :: !(Maybe Int)
  , requestBefore :: !(Maybe Int)
  , requestLimit :: !(Maybe Int)
  }
  deriving stock (Eq, Show)

data MarketQueryService = MarketQueryService
  { fetchSnapshot :: MarketId -> IO (Either QueryFailure MarketSnapshot)
  , fetchStockHistory :: MarketId -> T.Text -> IO (Either QueryFailure StockHistory)
  , fetchCandles :: MarketId -> T.Text -> CandleRequest -> IO (Either QueryFailure [Candle])
  , fetchTrades
      :: MarketId -> T.Text -> Maybe Int -> Maybe Int -> IO (Either QueryFailure [Trade])
  , fetchFocus :: MarketId -> T.Text -> IO (Either QueryFailure FocusView)
  , fetchPulses
      :: MarketId -> Maybe Int -> Maybe Int -> IO (Either QueryFailure [PulseRecord])
  , fetchSessions :: MarketId -> IO (Either QueryFailure [SessionSummary])
  }

mkMarketQueryService :: MarketReader -> MarketQueryService
mkMarketQueryService reader =
  MarketQueryService
    { fetchSnapshot = found . readSnapshot reader
    , fetchStockHistory = \marketId rawCode ->
        withStockCode rawCode (readStockHistory reader marketId)
    , fetchCandles = \marketId rawCode request ->
        either rejected (withStockCode rawCode . candlesFor marketId) (candleQueryOf request)
    , fetchTrades = \marketId rawCode before limit ->
        withStockCode rawCode $ \code ->
          readTrades reader marketId code before (clampLimit tradeLimitPolicy limit)
    , fetchFocus = \marketId rawCode -> withStockCode rawCode (readFocus reader marketId)
    , fetchPulses = \marketId session limit ->
        found (readPulses reader marketId session (clampLimit pulseLimitPolicy limit))
    , fetchSessions = found . readSessions reader
    }
  where
    candlesFor marketId query code = readCandles reader marketId code query

candleQueryOf :: CandleRequest -> Either QueryError CandleQuery
candleQueryOf request =
  buildCandleQuery
    (requestInterval request)
    (requestSession request)
    (requestBefore request)
    (requestLimit request)

withStockCode :: T.Text -> (T.Text -> IO (Maybe a)) -> IO (Either QueryFailure a)
withStockCode rawCode lookupFor =
  either rejected (found . lookupFor) (normalizeStockCode rawCode)

rejected :: QueryError -> IO (Either QueryFailure a)
rejected = pure . Left . QueryRejected

found :: IO (Maybe a) -> IO (Either QueryFailure a)
found = fmap (maybe (Left QueryNotFound) Right)
