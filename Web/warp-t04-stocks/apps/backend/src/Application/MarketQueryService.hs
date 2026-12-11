module Application.MarketQueryService
  ( CandleRequest (..)
  , MarketQueryService (..)
  , mkMarketQueryService
  ) where

import Data.Text qualified as T

import Application.Ports (MarketQueryPort (..))

import Domain.MarketQuery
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
import Domain.MarketRecord (PulseRecord)
import Domain.MarketTypes (Candle, MarketId, Trade)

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

mkMarketQueryService :: MarketQueryPort -> MarketQueryService
mkMarketQueryService port =
  MarketQueryService
    { fetchSnapshot = found . querySnapshot port
    , fetchStockHistory = \marketId rawCode ->
        withStockCode rawCode (queryStockHistory port marketId)
    , fetchCandles = \marketId rawCode request ->
        either rejected (withStockCode rawCode . candlesFor marketId) (candleQueryOf request)
    , fetchTrades = \marketId rawCode before limit ->
        withStockCode rawCode $ \code ->
          queryTrades port marketId code before (clampLimit tradeLimitPolicy limit)
    , fetchFocus = \marketId rawCode -> withStockCode rawCode (queryFocus port marketId)
    , fetchPulses = \marketId session limit ->
        found (queryPulses port marketId session (clampLimit pulseLimitPolicy limit))
    , fetchSessions = found . querySessions port
    }
  where
    candlesFor marketId query code = queryCandles port marketId code query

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
