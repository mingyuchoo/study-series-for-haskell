{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketRows
  ( CandleRow (..)
  , FlowRow (..)
  , MarketDataCorrupt (..)
  , StateRow (..)
  , StockRow (..)
  , TradeRow (..)
  , activityFlag
  , assembleStockSnapshots
  , assembleStocks
  , checkpointFromRow
  , decodeJsonField
  , decodeSectors
  , encodeJsonText
  , encodeSectors
  , groupCandles
  , loadDailyCandleRowsIn
  , loadFlowRowsIn
  , loadMinuteCandleRowsIn
  , loadRecentTradesIn
  , loadStateRowIn
  , loadStockRowsIn
  , loadStockSnapshotsIn
  , loadStocksIn
  , marketKey
  , orCorrupt
  , relativeDays
  , stateActivity
  ) where

import Control.Exception (Exception, throwIO)

import Data.Aeson (FromJSON, ToJSON, eitherDecodeStrict, encode)
import Data.ByteString.Lazy qualified as LBS
import Data.List (sortBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Ord (comparing)
import Data.Sequence qualified as Seq
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector.Unboxed qualified as VU

import Database.SQLite.Simple.FromRow (FromRow (..), field)
import Database.SQLite.Simple.ToField (ToField (..))

import Domain.Market.Query (StockSnapshot (..))
import Domain.Market.Record (MarketCheckpoint (..), daysAgoAt)
import Domain.Market.Types
  ( Breadth (..)
  , Candle (..)
  , MarketActivity (..)
  , MarketId (..)
  , Quote (..)
  , SectorMean (..)
  , Stock (..)
  , Trade (..)
  , TradeFlow (..)
  , isRunning
  , sectorFromId
  , tapeLimit
  )

import Infrastructure.Database.Connection (ReadSession, queryInSession)

newtype MarketDataCorrupt = MarketDataCorrupt T.Text
  deriving stock (Show)

instance Exception MarketDataCorrupt

marketKey :: MarketId -> Int
marketKey (MarketId key) = key

data StateRow = StateRow
  { stateSessionNo :: !Int
  , stateClock :: !Int
  , stateTicks :: !Int
  , statePulse :: !Int
  , stateComposite :: !Double
  , stateLastMean :: !Double
  , stateBreadth :: !Breadth
  , stateSectors :: !T.Text
  , stateOthers :: !T.Text
  , stateTradeId :: !Int
  , stateRng :: !Integer
  , stateUpdatesInSecond :: !Int
  , stateRunning :: !Bool
  }

stateActivity :: StateRow -> MarketActivity
stateActivity row
  | stateRunning row = Running
  | otherwise = Paused

activityFlag :: MarketActivity -> Bool
activityFlag = isRunning

instance FromRow StateRow where
  fromRow =
    StateRow
      <$> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> (Breadth <$> field <*> field <*> field)
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field

data StockRow = StockRow
  { stockRowOrder :: !Int
  , stockRowCode :: !T.Text
  , stockRowName :: !T.Text
  , stockRowSector :: !T.Text
  , stockRowTick :: !Double
  , stockRowSigma :: !Double
  , stockRowAnchor :: !Double
  , stockRowQuote :: !Quote
  }

instance FromRow StockRow where
  fromRow =
    StockRow
      <$> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> ( Quote
              <$> field
              <*> field
              <*> field
              <*> field
              <*> field
              <*> field
              <*> field
              <*> field
              <*> field
          )

data CandleRow = CandleRow !T.Text !Candle

instance FromRow CandleRow where
  fromRow =
    CandleRow
      <$> field
      <*> (Candle <$> field <*> field <*> field <*> field <*> field <*> field <*> field)

newtype FlowRow = FlowRow (T.Text, TradeFlow)

instance FromRow FlowRow where
  fromRow = do
    code <- field
    buy <- (,,,) <$> field <*> field <*> field <*> field
    sell <- (,,,) <$> field <*> field <*> field <*> field
    pure (FlowRow (code, TradeFlow buy sell))

newtype TradeRow = TradeRow Trade

instance FromRow TradeRow where
  fromRow =
    fmap TradeRow (Trade <$> field <*> field <*> field <*> field <*> field <*> field)

loadStateRowIn :: ReadSession -> MarketId -> IO (Maybe StateRow)
loadStateRowIn session marketId =
  listToMaybe
    <$> queryInSession
      session
      "SELECT session_no, clock, ticks, pulse, composite, last_mean, \
      \breadth_up, breadth_down, breadth_flat, sectors, others, trade_id, rng_state, \
      \updates_in_second, running \
      \FROM market_state WHERE market_id = ?"
      [toField (marketKey marketId)]

loadStockRowsIn :: ReadSession -> MarketId -> IO [StockRow]
loadStockRowsIn session marketId =
  sortOn stockRowOrder
    <$> queryInSession
      session
      "SELECT s.display_order, s.code, s.name, s.sector, s.tick_size, s.sigma, q.anchor, \
      \q.last, q.open, q.high, q.low, q.prev_close, q.volume, q.turnover, q.dir, q.changed_at \
      \FROM quotes q JOIN stocks s ON s.code = q.stock_code \
      \WHERE q.market_id = ?"
      [toField (marketKey marketId)]

loadMinuteCandleRowsIn :: ReadSession -> MarketId -> Int -> IO [CandleRow]
loadMinuteCandleRowsIn session marketId sessionNo =
  queryInSession
    session
    "SELECT stock_code, t, o, h, l, c, v, a FROM candles_minute \
    \WHERE market_id = ? AND session_no = ?"
    [toField (marketKey marketId), toField sessionNo]

loadDailyCandleRowsIn :: ReadSession -> MarketId -> Int -> IO [CandleRow]
loadDailyCandleRowsIn session marketId sessionNo =
  queryInSession
    session
    "SELECT stock_code, day_index, o, h, l, c, v, a FROM candles_daily \
    \WHERE market_id = ? AND day_index >= ? ORDER BY stock_code, day_index"
    [toField (marketKey marketId), toField sessionNo]

loadFlowRowsIn :: ReadSession -> MarketId -> IO [FlowRow]
loadFlowRowsIn session marketId =
  queryInSession
    session
    "SELECT stock_code, buy_small, buy_medium, buy_large, buy_block, \
    \sell_small, sell_medium, sell_large, sell_block \
    \FROM trade_flows WHERE market_id = ?"
    [toField (marketKey marketId)]

loadStocksIn :: ReadSession -> MarketId -> Int -> IO [Stock]
loadStocksIn session marketId sessionNo = do
  stockRows <- loadStockRowsIn session marketId
  minuteRows <- loadMinuteCandleRowsIn session marketId sessionNo
  dailyRows <- loadDailyCandleRowsIn session marketId sessionNo
  assembleStocks sessionNo stockRows minuteRows dailyRows

loadStockSnapshotsIn :: ReadSession -> MarketId -> Int -> IO [StockSnapshot]
loadStockSnapshotsIn session marketId sessionNo = do
  stockRows <- loadStockRowsIn session marketId
  minuteRows <- loadMinuteCandleRowsIn session marketId sessionNo
  assembleStockSnapshots stockRows minuteRows

assembleStocks :: Int -> [StockRow] -> [CandleRow] -> [CandleRow] -> IO [Stock]
assembleStocks sessionNo stockRows minuteRows dailyRows =
  traverse (orCorrupt . stockFromRow minutesByCode daysByCode) stockRows
  where
    minutesByCode = groupCandles minuteRows
    daysByCode = Map.map (relativeDays sessionNo) (groupCandles dailyRows)

assembleStockSnapshots :: [StockRow] -> [CandleRow] -> IO [StockSnapshot]
assembleStockSnapshots stockRows minuteRows =
  traverse (orCorrupt . stockSnapshotFromRow (groupCandles minuteRows)) stockRows

relativeDays :: Int -> [Candle] -> [Candle]
relativeDays sessionNo = map (\c -> c {candleT = daysAgoAt sessionNo (candleT c)})

loadRecentTradesIn :: ReadSession -> MarketId -> Int -> T.Text -> IO [Trade]
loadRecentTradesIn session marketId sessionNo code = do
  rows <-
    queryInSession
      session
      "SELECT id, stock_code, t, price, size, side FROM (\
      \SELECT id, stock_code, session_no, t, price, size, side FROM trades \
      \WHERE market_id = ? AND stock_code = ? ORDER BY id DESC LIMIT ?\
      \) WHERE session_no = ? ORDER BY id DESC"
      [toField (marketKey marketId), toField code, toField tapeLimit, toField sessionNo]
  pure [t | TradeRow t <- rows]

groupCandles :: [CandleRow] -> Map.Map T.Text [Candle]
groupCandles = Map.map (sortBy (comparing candleT) . reverse) . foldl' insertRow Map.empty
  where
    insertRow acc (CandleRow code candle) =
      Map.alter (Just . maybe [candle] (candle :)) code acc

checkpointFromRow :: StateRow -> Either T.Text MarketCheckpoint
checkpointFromRow row = do
  sectors <- decodeSectors (stateSectors row)
  others <- decodeJsonField "others" (stateOthers row)
  pure
    MarketCheckpoint
      { checkpointSessionNo = stateSessionNo row
      , checkpointClock = stateClock row
      , checkpointTicks = stateTicks row
      , checkpointPulse = statePulse row
      , checkpointComposite = stateComposite row
      , checkpointLastMean = stateLastMean row
      , checkpointBreadth = stateBreadth row
      , checkpointSectors = sectors
      , checkpointOthers = VU.fromList others
      , checkpointTradeId = stateTradeId row
      , checkpointRng = fromInteger (stateRng row)
      , checkpointUpdatesInSecond = stateUpdatesInSecond row
      }

stockFromRow
  :: Map.Map T.Text [Candle] -> Map.Map T.Text [Candle] -> StockRow -> Either T.Text Stock
stockFromRow minutesByCode daysByCode row = do
  sector <-
    maybe
      (Left ("unknown sector " <> stockRowSector row <> " for " <> code))
      Right
      (sectorFromId (stockRowSector row))
  pure
    Stock
      { stockCode = code
      , stockName = stockRowName row
      , stockSector = sector
      , stockTick = stockRowTick row
      , stockSigma = stockRowSigma row
      , stockAnchor = stockRowAnchor row
      , stockQuote = stockRowQuote row
      , stockMinutes = Seq.fromList (Map.findWithDefault [] code minutesByCode)
      , stockDays = Map.findWithDefault [] code daysByCode
      }
  where
    code = stockRowCode row

stockSnapshotFromRow
  :: Map.Map T.Text [Candle] -> StockRow -> Either T.Text StockSnapshot
stockSnapshotFromRow minutesByCode row = do
  sector <-
    maybe
      (Left ("unknown sector " <> stockRowSector row <> " for " <> code))
      Right
      (sectorFromId (stockRowSector row))
  pure
    StockSnapshot
      { stockSnapshotCode = code
      , stockSnapshotName = stockRowName row
      , stockSnapshotSector = sector
      , stockSnapshotTick = stockRowTick row
      , stockSnapshotQuote = stockRowQuote row
      , stockSnapshotMinutes = Seq.fromList (Map.findWithDefault [] code minutesByCode)
      }
  where
    code = stockRowCode row

encodeSectors :: [SectorMean] -> T.Text
encodeSectors sectors =
  encodeJsonText [(sectorMeanId s, sectorMeanLabel s, sectorMeanChange s) | s <- sectors]

decodeSectors :: T.Text -> Either T.Text [SectorMean]
decodeSectors raw = do
  triples <- decodeJsonField "sectors" raw
  pure [SectorMean sid label change | (sid, label, change) <- triples]

encodeJsonText :: (ToJSON a) => a -> T.Text
encodeJsonText = TE.decodeUtf8 . LBS.toStrict . encode

decodeJsonField :: (FromJSON a) => T.Text -> T.Text -> Either T.Text a
decodeJsonField name raw =
  either
    (\err -> Left ("invalid " <> name <> ": " <> T.pack err))
    Right
    (eitherDecodeStrict (TE.encodeUtf8 raw))

orCorrupt :: Either T.Text a -> IO a
orCorrupt = either (throwIO . MarketDataCorrupt) pure
