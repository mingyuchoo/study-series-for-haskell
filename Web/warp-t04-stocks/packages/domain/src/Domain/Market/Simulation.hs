module Domain.Market.Simulation
  ( MarketState (..)
  , baselineStocks
  , bucketIndex
  , initialMarket
  , knownStockCode
  , listOrderedStocks
  , rebuildMicro
  , stepMarket
  , stepMarketBatch
  ) where

import Control.Monad (mfilter)

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Sequence (Seq ((:|>)))
import Data.Sequence qualified as Seq
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as VU
import Data.Word (Word32)

import Domain.Market.Random
  ( RngState
  , mkRng
  , nextGauss
  , nextIntRange
  , nextLotSize
  , nextUniform
  )
import Domain.Market.Session (isSessionOver, openNextSession)
import Domain.Market.Types
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , SectorMean (..)
  , SessionClose (..)
  , Stock (..)
  , StockMicro (..)
  , StockSpec (..)
  , TickDelta (..)
  , Trade (..)
  , TradeFlow (..)
  , allSectors
  , bookLevels
  , indexBase
  , openSeconds
  , quotePercent
  , roundToTick
  , sectorId
  , sectorLabel
  , startSeconds
  , stockListing
  , tapeLimit
  , ticksPerSecond
  , totalIssues
  )

data MarketState = MarketState
  { marketStocks :: !(Map.Map T.Text Stock)
  , marketMicro :: !(Map.Map T.Text StockMicro)
  , marketOrder :: ![T.Text]
  , marketSessionNo :: !Int
  , marketClock :: !Int
  , marketTicks :: !Int
  , marketPulse :: !Int
  , marketComposite :: !Double
  , marketOthers :: !(VU.Vector Double)
  , marketLastMean :: !Double
  , marketBreadth :: !Breadth
  , marketSectors :: ![SectorMean]
  , marketTradeId :: !Int
  , marketRng :: !RngState
  , marketUpdatesInSecond :: !Int
  }
  deriving stock (Show)

data StepAcc = StepAcc
  { accStocks :: !(Map.Map T.Text Stock)
  , accMicro :: !(Map.Map T.Text StockMicro)
  , accChanged :: ![(T.Text, Quote, Candle)]
  , accBooks :: !(Map.Map T.Text OrderBook)
  , accNewTrades :: ![Trade]
  , accTradeId :: !Int
  , accUpdates :: !Int
  , accMeanSum :: !Double
  , accRng :: !RngState
  }

data TradeRun = TradeRun
  { runLast :: !Double
  , runHigh :: !Double
  , runLow :: !Double
  , runVolume :: !Int
  , runTurnover :: !Double
  , runSide :: !Int
  , runNewTrades :: ![Trade]
  , runTradeId :: !Int
  , runFlow :: !TradeFlow
  , runDepth :: !(IntMap.IntMap Double)
  , runTargets :: !(IntMap.IntMap Double)
  , runRng :: !RngState
  }

activeTickProbability :: Double
activeTickProbability = 0.3

tradesPerActiveTick :: Int
tradesPerActiveTick = 1

blockTradeProbability :: Double
blockTradeProbability = 0.035

listOrderedStocks :: MarketState -> [Stock]
listOrderedStocks st =
  mapMaybe (`Map.lookup` marketStocks st) (marketOrder st)

baselineStockList :: [Stock]
baselineStockList =
  zipWith makeStock [0 ..] stockListing

baselineStocks :: Map.Map T.Text Stock
baselineStocks = Map.fromList [(stockCode s, s) | s <- baselineStockList]

baselineOrder :: [T.Text]
baselineOrder = map stockCode baselineStockList

initialMarket :: Word32 -> MarketState
initialMarket liveSeed =
  let stockMap = baselineStocks
      rng0 = mkRng liveSeed
      mean0 = computeMeanChange stockMap
      otherCount = max 0 (totalIssues - Map.size stockMap)
      (othersVec, rng1) = buildOthers otherCount mean0 rng0
      (microMap, rng2) = seedMicros baselineStockList rng1
   in MarketState
        { marketStocks = stockMap
        , marketMicro = microMap
        , marketOrder = baselineOrder
        , marketSessionNo = 1
        , marketClock = startSeconds
        , marketTicks = 0
        , marketPulse = 0
        , marketComposite = indexBase * (1.0 + mean0)
        , marketOthers = othersVec
        , marketLastMean = mean0
        , marketBreadth = computeBreadth stockMap othersVec
        , marketSectors = computeSectorMeans stockMap
        , marketTradeId = 0
        , marketRng = rng2
        , marketUpdatesInSecond = 0
        }

knownStockCode :: MarketState -> Maybe T.Text -> Maybe T.Text
knownStockCode st = mfilter (`Map.member` marketStocks st)

seedMicros :: [Stock] -> RngState -> (Map.Map T.Text StockMicro, RngState)
seedMicros stocks rngInit =
  foldl' addMicro (Map.empty, rngInit) stocks
  where
    addMicro (acc, rng0) stock =
      let (micro, rng1) = seedMicro stock rng0
       in (Map.insert (stockCode stock) micro acc, rng1)

seedMicro :: Stock -> RngState -> (StockMicro, RngState)
seedMicro stock rng0 =
  let (micro, rng1) = rebuildMicro stock (TradeFlow (0, 0, 0, 0) (0, 0, 0, 0)) [] rng0
      (flow, rng2) = seedInitialFlow (quoteVolume (stockQuote stock)) rng1
   in (micro {microFlow = flow}, rng2)

rebuildMicro :: Stock -> TradeFlow -> [Trade] -> RngState -> (StockMicro, RngState)
rebuildMicro stock flow trades rng0 =
  let lastP = quoteLast (stockQuote stock)
      (book, depth, targets, rng1) =
        layBook stock (lastP - stockTick stock) lastP IntMap.empty IntMap.empty rng0
   in ( StockMicro
          { microDepth = depth
          , microTargets = targets
          , microBook = book
          , microTrades = take tapeLimit trades
          , microFlow = flow
          }
      , rng1
      )

makeStock :: Int -> StockSpec -> Stock
makeStock idx spec =
  let seed = fromIntegral (idx * 7919 + 17) :: Word32
      rng0 = mkRng seed
      prevC = specPrevClose spec
      sigma = specSigma spec
      tick
        | prevC < 10.0 = 0.005
        | otherwise = 0.01
      (daysList, rng1) = generateDays 120 prevC sigma tick [] rng0
      (gOpen, rng2) = nextGauss rng1
      openPrice = roundToTick (prevC * (1.0 + gOpen * sigma * 4.0)) tick
      (minutesSeq, lastP, hiP, loP, vol, turn) =
        generateInitialMinutes openSeconds startSeconds openPrice prevC sigma tick rng2
      q =
        Quote
          { quoteLast = lastP
          , quoteOpen = openPrice
          , quoteHigh = hiP
          , quoteLow = loP
          , quotePrevClose = prevC
          , quoteVolume = vol
          , quoteTurnover = turn
          , quoteDir = 0
          , quoteChangedAt = -1
          }
   in Stock
        { stockCode = specCode spec
        , stockName = specName spec
        , stockSector = specSector spec
        , stockTick = tick
        , stockSigma = sigma
        , stockAnchor = prevC
        , stockQuote = q
        , stockMinutes = minutesSeq
        , stockDays = daysList
        }

generateDays
  :: Int
  -> Double
  -> Double
  -> Double
  -> [Candle]
  -> RngState
  -> ([Candle], RngState)
generateDays dayIdx closeP sigma tick acc rng0
  | dayIdx <= 0 = (acc, rng0)
  | otherwise =
      let (g0, rng1) = nextGauss rng0
          (uH, rng2) = nextUniform rng1
          (uL, rng3) = nextUniform rng2
          (uV, rng4) = nextUniform rng3
          o = closeP * (1.0 - g0 * sigma * 6.0)
          c = closeP
          h = max o c * (1.0 + uH * sigma * 14.0)
          l = min o c * (1.0 - uL * sigma * 14.0)
          v = round (2000000.0 + uV * 6000000.0) :: Int
          candle =
            Candle
              { candleT = 121 - dayIdx
              , candleO = roundToTick o tick
              , candleH = roundToTick h tick
              , candleL = roundToTick l tick
              , candleC = roundToTick c tick
              , candleV = v
              , candleA = roundToTick c tick
              }
       in generateDays (dayIdx - 1) o sigma tick (candle : acc) rng4

generateInitialMinutes
  :: Int
  -> Int
  -> Double
  -> Double
  -> Double
  -> Double
  -> RngState
  -> (Seq.Seq Candle, Double, Double, Double, Int, Double)
generateInitialMinutes tStart tEnd initP prevC sigma tick =
  go tStart initP initP initP 0 0.0 Seq.empty
  where
    go t curP hiP loP totVol totTurn acc rng0
      | t >= tEnd = (acc, curP, hiP, loP, totVol, totTurn)
      | otherwise =
          let (p1, mHi, mLo, mVol, totVol1, totTurn1, rng1) =
                stepMinuteSubticks 15 curP curP curP 0 totVol totTurn prevC sigma tick rng0
              avgP
                | totVol1 > 0 = totTurn1 / fromIntegral totVol1
                | otherwise = p1
              candle =
                Candle
                  { candleT = t
                  , candleO = curP
                  , candleH = mHi
                  , candleL = mLo
                  , candleC = p1
                  , candleV = mVol
                  , candleA = avgP
                  }
           in go
                (t + 60)
                p1
                (max hiP mHi)
                (min loP mLo)
                totVol1
                totTurn1
                (acc Seq.|> candle)
                rng1

stepMinuteSubticks
  :: Int
  -> Double
  -> Double
  -> Double
  -> Int
  -> Int
  -> Double
  -> Double
  -> Double
  -> Double
  -> RngState
  -> (Double, Double, Double, Int, Int, Double, RngState)
stepMinuteSubticks n curP mHi mLo mVol totVol totTurn prevC sigma tick rng0
  | n <= 0 = (curP, mHi, mLo, mVol, totVol, totTurn, rng0)
  | otherwise =
      let (g, rng1) = nextGauss rng0
          nextP =
            roundToTick
              (curP + g * sigma * 2.0 * curP - 0.002 * (curP - prevC))
              tick
          (sz, rng2) = nextLotSize rng1
          totVol1 = totVol + sz
          totTurn1 = totTurn + fromIntegral sz * nextP
       in stepMinuteSubticks
            (n - 1)
            nextP
            (max mHi nextP)
            (min mLo nextP)
            (mVol + sz)
            totVol1
            totTurn1
            prevC
            sigma
            tick
            rng2

buildOthers :: Int -> Double -> RngState -> (VU.Vector Double, RngState)
buildOthers count mean0 =
  go count []
  where
    go n acc rng0
      | n <= 0 = (VU.fromList (reverse acc), rng0)
      | otherwise =
          let (u, rng1) = nextUniform rng0
              (g, rng2) = nextGauss rng1
              val = mean0 * 100.0 * (0.4 + u) + g * 0.7
           in go (n - 1) (val : acc) rng2

computeMeanChange :: Map.Map T.Text Stock -> Double
computeMeanChange stocks
  | Map.null stocks = 0.0
  | otherwise =
      let total = Map.foldl' (\acc s -> acc + changeRatio (stockQuote s)) 0.0 stocks
       in total / fromIntegral (Map.size stocks)

changeRatio :: Quote -> Double
changeRatio q = (quoteLast q - quotePrevClose q) / quotePrevClose q

computeBreadth :: Map.Map T.Text Stock -> VU.Vector Double -> Breadth
computeBreadth stocks others =
  let (u1, d1) =
        Map.foldl'
          (\acc s -> tallyChange (quotePercent (stockQuote s)) acc)
          (0, 0)
          stocks
      (u2, d2) = VU.foldl' (flip tallyChange) (u1, d1) others
      flatCount = max 0 (totalIssues - u2 - d2)
   in Breadth {breadthUp = u2, breadthDown = d2, breadthFlat = flatCount}

tallyChange :: Double -> (Int, Int) -> (Int, Int)
tallyChange c (u, d)
  | c > 0.02 = (u + 1, d)
  | c < -0.02 = (u, d + 1)
  | otherwise = (u, d)

computeSectorMeans :: Map.Map T.Text Stock -> [SectorMean]
computeSectorMeans stocks =
  map build allSectors
  where
    allList = Map.elems stocks
    build sec =
      let members = filter (\s -> stockSector s == sec) allList
          avg
            | null members = 0.0
            | otherwise =
                sum (map (quotePercent . stockQuote) members)
                  / fromIntegral (length members)
       in SectorMean
            { sectorMeanId = sectorId sec
            , sectorMeanLabel = sectorLabel sec
            , sectorMeanChange = avg
            }

seedInitialFlow :: Int -> RngState -> (TradeFlow, RngState)
seedInitialFlow vol rng0 =
  let (b0, rng1) = scaled vol 0.34 0.48 rng0
      (b1, rng2) = scaled vol 0.31 0.48 rng1
      (b2, rng3) = scaled vol 0.21 0.48 rng2
      (b3, rng4) = scaled vol 0.14 0.48 rng3
      (s0, rng5) = scaled vol 0.34 0.44 rng4
      (s1, rng6) = scaled vol 0.31 0.44 rng5
      (s2, rng7) = scaled vol 0.21 0.44 rng6
      (s3, rng8) = scaled vol 0.14 0.44 rng7
   in (TradeFlow (b0, b1, b2, b3) (s0, s1, s2, s3), rng8)
  where
    scaled v share base r0 =
      let (u, r1) = nextUniform r0
       in (round (fromIntegral v * share * (base + u * 0.1)), r1)

ensureRestingSize
  :: Int
  -> IntMap.IntMap Double
  -> IntMap.IntMap Double
  -> RngState
  -> (Double, IntMap.IntMap Double, IntMap.IntMap Double, RngState)
ensureRestingSize step depthMap targetsMap rng0 =
  case IntMap.lookup step depthMap of
    Just sz -> (sz, depthMap, targetsMap, rng0)
    Nothing ->
      let (lot, rng1) = nextLotSize rng0
          (mult, rng2) = nextIntRange 3 8 rng1
          sz = fromIntegral (lot * mult)
       in (sz, IntMap.insert step sz depthMap, IntMap.insert step sz targetsMap, rng2)

driftBook
  :: Int
  -> IntMap.IntMap Double
  -> IntMap.IntMap Double
  -> RngState
  -> (IntMap.IntMap Double, IntMap.IntMap Double, RngState)
driftBook atStep depth0 targets0 rng0 =
  foldl'
    stepOne
    (depth0, targets0, rng0)
    [atStep - bookLevels - 1 .. atStep + bookLevels + 1]
  where
    stepOne (dMap, tMap, r0) step =
      let (sz, dMap1, tMap1, r1) = ensureRestingSize step dMap tMap r0
          curTarget = fromMaybe sz (IntMap.lookup step tMap1)
          (uRetarget, r2) = nextUniform r1
          (target1, tMap2, r3) =
            case uRetarget < 0.004 of
              True ->
                let (lot, ra) = nextLotSize r2
                    (mult, rb) = nextIntRange 3 8 ra
                    nt = fromIntegral (lot * mult)
                 in (nt, IntMap.insert step nt tMap1, rb)
              False -> (curTarget, tMap1, r2)
          (g, r4) = nextGauss r3
          nextSz = max 100.0 (sz + (target1 - sz) * 0.06 + g * target1 * 0.012)
       in (IntMap.insert step nextSz dMap1, tMap2, r4)

layBook
  :: Stock
  -> Double
  -> Double
  -> IntMap.IntMap Double
  -> IntMap.IntMap Double
  -> RngState
  -> (OrderBook, IntMap.IntMap Double, IntMap.IntMap Double, RngState)
layBook stock bidP askP depth0 targets0 rng0 =
  let (bidsRev, asksRev, depth1, targets1, rng1) =
        foldl' buildLevel ([], [], depth0, targets0, rng0) [0 .. bookLevels - 1]
   in (OrderBook (reverse bidsRev) (reverse asksRev), depth1, targets1, rng1)
  where
    tick = stockTick stock
    bidStep = round (bidP / tick) :: Int
    askStep = round (askP / tick) :: Int
    buildLevel (bs, as, d0, t0, r0) i =
      let bStep = bidStep - i
          aStep = askStep + i
          (bSz, d1, t1, r1) = ensureRestingSize bStep d0 t0 r0
          (aSz, d2, t2, r2) = ensureRestingSize aStep d1 t1 r1
          bLvl = BookLevel (fromIntegral bStep * tick) (round (bSz / 100.0) * 100)
          aLvl = BookLevel (fromIntegral aStep * tick) (round (aSz / 100.0) * 100)
       in (bLvl : bs, aLvl : as, d2, t2, r2)

bucketIndex :: Int -> Int
bucketIndex sz
  | sz <= 500 = 0
  | sz <= 2000 = 1
  | sz < 8000 = 2
  | otherwise = 3

addFlow :: Int -> Int -> TradeFlow -> TradeFlow
addFlow side sz flow
  | side > 0 = flow {flowBuy = bump (bucketIndex sz) sz (flowBuy flow)}
  | otherwise = flow {flowSell = bump (bucketIndex sz) sz (flowSell flow)}
  where
    bump 0 v (a, b, c, d) = (a + v, b, c, d)
    bump 1 v (a, b, c, d) = (a, b + v, c, d)
    bump 2 v (a, b, c, d) = (a, b, c + v, d)
    bump _ v (a, b, c, d) = (a, b, c, d + v)

stepMarket :: MarketState -> (MarketState, TickDelta)
stepMarket st =
  let (advanced, delta) = advanceTick st
   in case isSessionOver (marketClock advanced) of
        False -> (advanced, delta)
        True ->
          let (nextSession, closed) = openNextMarketSession advanced
           in (nextSession, delta {deltaSessionClose = Just closed})

stepMarketBatch :: Int -> MarketState -> [(MarketState, TickDelta)]
stepMarketBatch maxTicks = go (max 1 maxTicks) []
  where
    go remaining acc st =
      let step@(_, delta) = stepMarket st
          acc1 = step : acc
          hitBoundary = isJust (deltaPulse delta) || isJust (deltaSessionClose delta)
       in case remaining <= 1 || hitBoundary of
            True -> reverse acc1
            False -> go (remaining - 1) acc1 (fst step)

openNextMarketSession :: MarketState -> (MarketState, SessionClose)
openNextMarketSession st =
  let (stocks1, dailiesRev, rng1) =
        foldl' rollStock (marketStocks st, [], marketRng st) (marketOrder st)
      rollStock (acc, dailies, rng0) code =
        case Map.lookup code acc of
          Nothing -> (acc, dailies, rng0)
          Just stock ->
            let (stock1, daily, rngA) = openNextSession stock rng0
             in (Map.insert code stock1 acc, (code, daily) : dailies, rngA)
      mean0 = computeMeanChange stocks1
      (others1, rng2) = buildOthers (VU.length (marketOthers st)) mean0 rng1
      (micro1, rng3) = seedMicros (mapMaybe (`Map.lookup` stocks1) (marketOrder st)) rng2
      closed =
        SessionClose
          { closedSessionNo = marketSessionNo st
          , closedDailyCandles = reverse dailiesRev
          }
   in ( st
          { marketStocks = stocks1
          , marketMicro = micro1
          , marketSessionNo = marketSessionNo st + 1
          , marketClock = openSeconds
          , marketComposite = indexBase * (1.0 + mean0)
          , marketOthers = others1
          , marketLastMean = mean0
          , marketBreadth = computeBreadth stocks1 others1
          , marketSectors = computeSectorMeans stocks1
          , marketRng = rng3
          , marketUpdatesInSecond = 0
          }
      , closed
      )

advanceTick :: MarketState -> (MarketState, TickDelta)
advanceTick st =
  let nextTick = marketTicks st + 1
      nextClock = marketClock st + 1
      stepped =
        foldl'
          (stepOneStock nextTick nextClock)
          StepAcc
            { accStocks = marketStocks st
            , accMicro = marketMicro st
            , accChanged = []
            , accBooks = Map.empty
            , accNewTrades = []
            , accTradeId = marketTradeId st
            , accUpdates = 0
            , accMeanSum = 0.0
            , accRng = marketRng st
            }
          (marketOrder st)
      stocks1 = accStocks stepped
      micro1 = accMicro stepped
      stockCount = max 1 (length (marketOrder st))
      meanNow = accMeanSum stepped / fromIntegral stockCount
      compNow = indexBase * (1.0 + meanNow)
      updatesTotal = marketUpdatesInSecond st + accUpdates stepped
      isPulse = nextTick `mod` ticksPerSecond == 0
      (others1, lastMean1, breadth1, sectors1, pulse1, updatesNext, mPulseDelta, rng2) =
        case isPulse of
          False ->
            ( marketOthers st
            , marketLastMean st
            , marketBreadth st
            , marketSectors st
            , marketPulse st
            , updatesTotal
            , Nothing
            , accRng stepped
            )
          True ->
            let moved = (meanNow - marketLastMean st) * 100.0
                (othUpdated, rngA) = updateOthers moved (marketOthers st) (accRng stepped)
                br = computeBreadth stocks1 othUpdated
                secs = computeSectorMeans stocks1
                pNext = marketPulse st + 1
                pd =
                  PulseDelta
                    { pulseCount = pNext
                    , pulseBreadth = br
                    , pulseSectors = secs
                    , pulseFlows = Map.map microFlow micro1
                    , pulseUpdatesPerSec = updatesTotal
                    }
             in (othUpdated, meanNow, br, secs, pNext, 0, Just pd, rngA)
      nextState =
        st
          { marketStocks = stocks1
          , marketMicro = micro1
          , marketClock = nextClock
          , marketTicks = nextTick
          , marketPulse = pulse1
          , marketComposite = compNow
          , marketOthers = others1
          , marketLastMean = lastMean1
          , marketBreadth = breadth1
          , marketSectors = sectors1
          , marketTradeId = accTradeId stepped
          , marketRng = rng2
          , marketUpdatesInSecond = updatesNext
          }
      delta =
        TickDelta
          { deltaClock = nextClock
          , deltaTicks = nextTick
          , deltaComposite = compNow
          , deltaQuotes = reverse (accChanged stepped)
          , deltaBooks = accBooks stepped
          , deltaNewTrades = accNewTrades stepped
          , deltaPulse = mPulseDelta
          , deltaSessionClose = Nothing
          }
   in (nextState, delta)

updateOthers :: Double -> VU.Vector Double -> RngState -> (VU.Vector Double, RngState)
updateOthers moved vec rngInit =
  let len = VU.length vec
      go i acc rng0
        | i >= len = (VU.fromList (reverse acc), rng0)
        | otherwise =
            let prev = vec VU.! i
                (g, rng1) = nextGauss rng0
                beta = 0.5 + fromIntegral (i `mod` 7) / 7.0
                nextVal = prev + moved * beta + g * 0.035 - 0.004 * prev
             in go (i + 1) (nextVal : acc) rng1
   in go 0 [] rngInit

stepOneStock :: Int -> Int -> StepAcc -> T.Text -> StepAcc
stepOneStock tickNum nowSec acc code =
  case (,) <$> Map.lookup code (accStocks acc) <*> Map.lookup code (accMicro acc) of
    Nothing -> acc
    Just (stock, micro) ->
      let (uActive, rng1) = nextUniform (accRng acc)
       in case uActive <= activeTickProbability of
            False ->
              acc
                { accMeanSum = accMeanSum acc + changeRatio (stockQuote stock)
                , accRng = rng1
                }
            True -> tradeStock tickNum nowSec stock micro acc {accRng = rng1}

tradeStock :: Int -> Int -> Stock -> StockMicro -> StepAcc -> StepAcc
tradeStock tickNum nowSec stock micro acc =
  let code = stockCode stock
      q = stockQuote stock
      run =
        runTrades
          tradesPerActiveTick
          nowSec
          stock
          (startRun q micro (accTradeId acc) (accRng acc))
      (gAnchor, rng1) = nextGauss (runRng run)
      anchor1 = stockAnchor stock + gAnchor * stockSigma stock * 0.2 * stockAnchor stock
      last1 = runLast run
      dir1
        | last1 > quoteLast q = 1
        | last1 < quoteLast q = -1
        | otherwise = quoteDir q
      changedAt1
        | last1 /= quoteLast q = tickNum
        | otherwise = quoteChangedAt q
      q1 =
        q
          { quoteLast = last1
          , quoteHigh = runHigh run
          , quoteLow = runLow run
          , quoteVolume = runVolume run
          , quoteTurnover = runTurnover run
          , quoteDir = dir1
          , quoteChangedAt = changedAt1
          }
      avgPrice
        | runVolume run > 0 = runTurnover run / fromIntegral (runVolume run)
        | otherwise = last1
      (mins1, activeCandle) =
        updateMinuteCandle
          nowSec
          (quoteLast q)
          last1
          (runVolume run - quoteVolume q)
          avgPrice
          (stockMinutes stock)
      stock1 = stock {stockAnchor = anchor1, stockQuote = q1, stockMinutes = mins1}
      (book1, depth1, targets1, rng2) =
        relayBook stock1 last1 (runSide run) (runDepth run) (runTargets run) rng1
      micro1 =
        StockMicro
          { microDepth = depth1
          , microTargets = targets1
          , microBook = book1
          , microTrades = take tapeLimit (runNewTrades run <> microTrades micro)
          , microFlow = runFlow run
          }
   in acc
        { accStocks = Map.insert code stock1 (accStocks acc)
        , accMicro = Map.insert code micro1 (accMicro acc)
        , accChanged = (code, q1, activeCandle) : accChanged acc
        , accBooks = Map.insert code book1 (accBooks acc)
        , accNewTrades = runNewTrades run <> accNewTrades acc
        , accTradeId = runTradeId run
        , accUpdates = accUpdates acc + 1
        , accMeanSum = accMeanSum acc + changeRatio q1
        , accRng = rng2
        }

relayBook
  :: Stock
  -> Double
  -> Int
  -> IntMap.IntMap Double
  -> IntMap.IntMap Double
  -> RngState
  -> (OrderBook, IntMap.IntMap Double, IntMap.IntMap Double, RngState)
relayBook stock lastP side depth0 targets0 rng0 =
  let tick = stockTick stock
      atStep = round (lastP / tick) :: Int
      (depth1, targets1, rng1) = driftBook atStep depth0 targets0 rng0
      (bidP, askP)
        | side > 0 = (lastP - tick, lastP)
        | otherwise = (lastP, lastP + tick)
   in layBook stock bidP askP depth1 targets1 rng1

startRun :: Quote -> StockMicro -> Int -> RngState -> TradeRun
startRun q micro tid rng =
  TradeRun
    { runLast = quoteLast q
    , runHigh = quoteHigh q
    , runLow = quoteLow q
    , runVolume = quoteVolume q
    , runTurnover = quoteTurnover q
    , runSide = 1
    , runNewTrades = []
    , runTradeId = tid
    , runFlow = microFlow micro
    , runDepth = microDepth micro
    , runTargets = microTargets micro
    , runRng = rng
    }

runTrades :: Int -> Int -> Stock -> TradeRun -> TradeRun
runTrades count nowSec stock run
  | count <= 0 = run
  | otherwise = runTrades (count - 1) nowSec stock (executeTrade nowSec stock run)

executeTrade :: Int -> Stock -> TradeRun -> TradeRun
executeTrade nowSec stock run =
  let curP = runLast run
      tick = stockTick stock
      (g, rng1) = nextGauss (runRng run)
      move = g * stockSigma stock * curP - 0.003 * (curP - stockAnchor stock)
      nextP = roundToTick (curP + move) tick
      (uSide, rng2) = nextUniform rng1
      side
        | nextP > curP = 1
        | nextP < curP = -1
        | uSide < 0.5 = 1
        | otherwise = -1
      (baseSz, rng3) = nextLotSize rng2
      (uBlock, rng4) = nextUniform rng3
      (sz, rng5) =
        case uBlock < blockTradeProbability of
          True ->
            let (mult, rngA) = nextIntRange 8 23 rng4
             in (baseSz * mult, rngA)
          False -> (baseSz, rng4)
      tidNext = runTradeId run + 1
      atStep = round (nextP / tick) :: Int
      (restSz, depth1, targets1, rng6) =
        ensureRestingSize atStep (runDepth run) (runTargets run) rng5
      trade =
        Trade
          { tradeId = tidNext
          , tradeCode = stockCode stock
          , tradeT = nowSec
          , tradePrice = nextP
          , tradeSize = sz
          , tradeSide = side
          }
   in run
        { runLast = nextP
        , runHigh = max (runHigh run) nextP
        , runLow = min (runLow run) nextP
        , runVolume = runVolume run + sz
        , runTurnover = runTurnover run + fromIntegral sz * nextP
        , runSide = side
        , runNewTrades = trade : runNewTrades run
        , runTradeId = tidNext
        , runFlow = addFlow side sz (runFlow run)
        , runDepth = IntMap.insert atStep (max 100.0 (restSz - fromIntegral sz * 0.3)) depth1
        , runTargets = targets1
        , runRng = rng6
        }

updateMinuteCandle
  :: Int
  -> Double
  -> Double
  -> Int
  -> Double
  -> Seq.Seq Candle
  -> (Seq.Seq Candle, Candle)
updateMinuteCandle nowSec prevLast nextLast traded avgP mins =
  let bucketStart = nowSec - ((nowSec - openSeconds) `mod` 60)
   in case mins of
        prefix :|> cur
          | candleT cur == bucketStart ->
              let updated =
                    cur
                      { candleH = max (candleH cur) nextLast
                      , candleL = min (candleL cur) nextLast
                      , candleC = nextLast
                      , candleV = candleV cur + traded
                      , candleA = avgP
                      }
               in (prefix Seq.|> updated, updated)
        _ ->
          let fresh =
                Candle
                  { candleT = bucketStart
                  , candleO = prevLast
                  , candleH = max prevLast nextLast
                  , candleL = min prevLast nextLast
                  , candleC = nextLast
                  , candleV = traded
                  , candleA = avgP
                  }
           in (mins Seq.|> fresh, fresh)
