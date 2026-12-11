module Domain.Simulation
  ( MarketState (..)
  , bucketIndex
  , focusStock
  , initialMarket
  , listOrderedStocks
  , stepMarket
  ) where

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Sequence (Seq ((:|>)))
import Data.Sequence qualified as Seq
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as VU
import Data.Word (Word32)

import Domain.MarketTypes
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , SectorMean (..)
  , Stock (..)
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
import Domain.Random (RngState, mkRng, nextGauss, nextIntRange, nextLotSize, nextUniform)

data MarketState = MarketState
  { marketStocks :: !(Map.Map T.Text Stock)
  , marketOrder :: ![T.Text]
  , marketClock :: !Int
  , marketTicks :: !Int
  , marketPulse :: !Int
  , marketComposite :: !Double
  , marketOthers :: !(VU.Vector Double)
  , marketLastMean :: !Double
  , marketBreadth :: !Breadth
  , marketSectors :: ![SectorMean]
  , marketFocused :: !(Maybe T.Text)
  , marketDepth :: !(IntMap.IntMap Double)
  , marketTargets :: !(IntMap.IntMap Double)
  , marketBook :: !OrderBook
  , marketTrades :: ![Trade]
  , marketTradeId :: !Int
  , marketFlow :: !TradeFlow
  , marketRng :: !RngState
  , marketUpdatesInSecond :: !Int
  }
  deriving (Show)

listOrderedStocks :: MarketState -> [Stock]
listOrderedStocks st =
  mapMaybe (`Map.lookup` marketStocks st) (marketOrder st)

initialMarket :: Word32 -> Maybe T.Text -> MarketState
initialMarket liveSeed mFocus =
  let builtStocks = zipWith makeStock [0 ..] stockListing
      stockMap = Map.fromList [(stockCode s, s) | s <- builtStocks]
      orderCodes = map stockCode builtStocks
      rng0 = mkRng liveSeed
      mean0 = computeMeanChange stockMap
      otherCount = max 0 (totalIssues - length builtStocks)
      (othersVec, rng1) = buildOthers otherCount mean0 rng0
      breadth0 = computeBreadth stockMap othersVec
      sectors0 = computeSectorMeans stockMap
      baseState =
        MarketState
          { marketStocks = stockMap
          , marketOrder = orderCodes
          , marketClock = startSeconds
          , marketTicks = 0
          , marketPulse = 0
          , marketComposite = indexBase * (1.0 + mean0)
          , marketOthers = othersVec
          , marketLastMean = mean0
          , marketBreadth = breadth0
          , marketSectors = sectors0
          , marketFocused = Nothing
          , marketDepth = IntMap.empty
          , marketTargets = IntMap.empty
          , marketBook = OrderBook [] []
          , marketTrades = []
          , marketTradeId = 0
          , marketFlow = TradeFlow (0, 0, 0, 0) (0, 0, 0, 0)
          , marketRng = rng1
          , marketUpdatesInSecond = 0
          }
   in focusStock mFocus baseState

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
      let total =
            Map.foldl'
              ( \acc s ->
                  let q = stockQuote s
                   in acc + (quoteLast q - quotePrevClose q) / quotePrevClose q
              )
              0.0
              stocks
       in total / fromIntegral (Map.size stocks)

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

focusStock :: Maybe T.Text -> MarketState -> MarketState
focusStock mCode st =
  case mCode >>= (`Map.lookup` marketStocks st) of
    Nothing ->
      st
        { marketFocused = Nothing
        , marketDepth = IntMap.empty
        , marketTargets = IntMap.empty
        , marketBook = OrderBook [] []
        , marketTrades = []
        , marketFlow = TradeFlow (0, 0, 0, 0) (0, 0, 0, 0)
        }
    Just stock ->
      let q = stockQuote stock
          lastP = quoteLast q
          tick = stockTick stock
          (book1, depth1, targets1, rng1) =
            layBook stock (lastP - tick) lastP IntMap.empty IntMap.empty (marketRng st)
          (flow1, rng2) = seedInitialFlow (quoteVolume q) rng1
       in st
            { marketFocused = Just (stockCode stock)
            , marketDepth = depth1
            , marketTargets = targets1
            , marketBook = book1
            , marketTrades = []
            , marketFlow = flow1
            , marketRng = rng2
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
  let nextTick = marketTicks st + 1
      nextClock = marketClock st + 1
      ( stocks1
        , changedRev
        , newTradesRev
        , tradeId1
        , depth1
        , targets1
        , book1
        , flow1
        , updatesDelta
        , meanSum
        , rng1
        ) =
          foldl'
            (stepOneStock nextTick nextClock (marketFocused st))
            ( marketStocks st
            , []
            , []
            , marketTradeId st
            , marketDepth st
            , marketTargets st
            , marketBook st
            , marketFlow st
            , 0
            , 0.0
            , marketRng st
            )
            (marketOrder st)
      stockCount = max 1 (length (marketOrder st))
      meanNow = meanSum / fromIntegral stockCount
      compNow = indexBase * (1.0 + meanNow)
      updatesTotal = marketUpdatesInSecond st + updatesDelta
      trades1 =
        case newTradesRev of
          [] -> marketTrades st
          _ -> take tapeLimit (newTradesRev <> marketTrades st)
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
            , rng1
            )
          True ->
            let moved = (meanNow - marketLastMean st) * 100.0
                (othUpdated, rngA) = updateOthers moved (marketOthers st) rng1
                br = computeBreadth stocks1 othUpdated
                secs = computeSectorMeans stocks1
                pNext = marketPulse st + 1
                mFlow =
                  case marketFocused st of
                    Just _ -> Just flow1
                    Nothing -> Nothing
                pd =
                  PulseDelta
                    { pulseCount = pNext
                    , pulseBreadth = br
                    , pulseSectors = secs
                    , pulseFlow = mFlow
                    , pulseUpdatesPerSec = updatesTotal
                    }
             in (othUpdated, meanNow, br, secs, pNext, 0, Just pd, rngA)
      nextState =
        st
          { marketStocks = stocks1
          , marketClock = nextClock
          , marketTicks = nextTick
          , marketPulse = pulse1
          , marketComposite = compNow
          , marketOthers = others1
          , marketLastMean = lastMean1
          , marketBreadth = breadth1
          , marketSectors = sectors1
          , marketDepth = depth1
          , marketTargets = targets1
          , marketBook = book1
          , marketTrades = trades1
          , marketTradeId = tradeId1
          , marketFlow = flow1
          , marketRng = rng2
          , marketUpdatesInSecond = updatesNext
          }
      delta =
        TickDelta
          { deltaClock = nextClock
          , deltaTicks = nextTick
          , deltaComposite = compNow
          , deltaQuotes = reverse changedRev
          , deltaBook =
              case marketFocused st of
                Just _ -> Just book1
                Nothing -> Nothing
          , deltaNewTrades = newTradesRev
          , deltaPulse = mPulseDelta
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

stepOneStock
  :: Int
  -> Int
  -> Maybe T.Text
  -> ( Map.Map T.Text Stock
     , [(T.Text, Quote, Candle)]
     , [Trade]
     , Int
     , IntMap.IntMap Double
     , IntMap.IntMap Double
     , OrderBook
     , TradeFlow
     , Int
     , Double
     , RngState
     )
  -> T.Text
  -> ( Map.Map T.Text Stock
     , [(T.Text, Quote, Candle)]
     , [Trade]
     , Int
     , IntMap.IntMap Double
     , IntMap.IntMap Double
     , OrderBook
     , TradeFlow
     , Int
     , Double
     , RngState
     )
stepOneStock tickNum nowSec mFocus (sMap, chg, trds, tid, dMap, tMap, bk, fl, upd, mSum, rng0) code =
  case Map.lookup code sMap of
    Nothing -> (sMap, chg, trds, tid, dMap, tMap, bk, fl, upd, mSum, rng0)
    Just stock ->
      let isFocused = mFocus == Just code
          q = stockQuote stock
          (uSkip, rng1) = nextUniform rng0
       in case not isFocused && uSkip > 0.3 of
            True ->
              let deltaPct = (quoteLast q - quotePrevClose q) / quotePrevClose q
               in (sMap, chg, trds, tid, dMap, tMap, bk, fl, upd, mSum + deltaPct, rng1)
            False ->
              let (tradeCount, rng2) =
                    case isFocused of
                      True -> nextIntRange 1 3 rng1
                      False -> (1, rng1)
                  (last1, hi1, lo1, vol1, turn1, side1, trds1, tid1, fl1, dMap1, tMap1, rng3) =
                    runTrades
                      tradeCount
                      isFocused
                      nowSec
                      stock
                      (quoteLast q)
                      (quoteHigh q)
                      (quoteLow q)
                      (quoteVolume q)
                      (quoteTurnover q)
                      1
                      trds
                      tid
                      fl
                      dMap
                      tMap
                      rng2
                  (gAnchor, rng4) = nextGauss rng3
                  anchor1 = stockAnchor stock + gAnchor * stockSigma stock * 0.2 * stockAnchor stock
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
                      , quoteHigh = hi1
                      , quoteLow = lo1
                      , quoteVolume = vol1
                      , quoteTurnover = turn1
                      , quoteDir = dir1
                      , quoteChangedAt = changedAt1
                      }
                  tradedVol = vol1 - quoteVolume q
                  avgPrice
                    | vol1 > 0 = turn1 / fromIntegral vol1
                    | otherwise = last1
                  (mins1, activeCandle) =
                    updateMinuteCandle nowSec (quoteLast q) last1 tradedVol avgPrice (stockMinutes stock)
                  stock1 =
                    stock
                      { stockAnchor = anchor1
                      , stockQuote = q1
                      , stockMinutes = mins1
                      }
                  sMap1 = Map.insert code stock1 sMap
                  deltaPct = (last1 - quotePrevClose q) / quotePrevClose q
                  (bk1, dMap2, tMap2, rng5) =
                    case isFocused of
                      False -> (bk, dMap1, tMap1, rng4)
                      True ->
                        let atStep = round (last1 / stockTick stock) :: Int
                            (dDrifted, tDrifted, rngA) = driftBook atStep dMap1 tMap1 rng4
                            bidP
                              | side1 > 0 = last1 - stockTick stock
                              | otherwise = last1
                            askP
                              | side1 > 0 = last1
                              | otherwise = last1 + stockTick stock
                         in layBook stock1 bidP askP dDrifted tDrifted rngA
               in ( sMap1
                  , (code, q1, activeCandle) : chg
                  , trds1
                  , tid1
                  , dMap2
                  , tMap2
                  , bk1
                  , fl1
                  , upd + 1
                  , mSum + deltaPct
                  , rng5
                  )

runTrades
  :: Int
  -> Bool
  -> Int
  -> Stock
  -> Double
  -> Double
  -> Double
  -> Int
  -> Double
  -> Int
  -> [Trade]
  -> Int
  -> TradeFlow
  -> IntMap.IntMap Double
  -> IntMap.IntMap Double
  -> RngState
  -> ( Double
     , Double
     , Double
     , Int
     , Double
     , Int
     , [Trade]
     , Int
     , TradeFlow
     , IntMap.IntMap Double
     , IntMap.IntMap Double
     , RngState
     )
runTrades count isFocused nowSec stock curP curH curL curV curT curSide trds tid fl dMap tMap rng0
  | count <= 0 = (curP, curH, curL, curV, curT, curSide, trds, tid, fl, dMap, tMap, rng0)
  | otherwise =
      let (g, rng1) = nextGauss rng0
          move = g * stockSigma stock * curP - 0.003 * (curP - stockAnchor stock)
          nextP = roundToTick (curP + move) (stockTick stock)
          (uSide, rng2) = nextUniform rng1
          side
            | nextP > curP = 1
            | nextP < curP = -1
            | uSide < 0.5 = 1
            | otherwise = -1
          (baseSz, rng3) = nextLotSize rng2
          (uBlock, rng4) = nextUniform rng3
          (sz, rng5) =
            case isFocused && uBlock < 0.035 of
              True ->
                let (mult, rngA) = nextIntRange 8 23 rng4
                 in (baseSz * mult, rngA)
              False -> (baseSz, rng4)
          vol1 = curV + sz
          turn1 = curT + fromIntegral sz * nextP
          hi1 = max curH nextP
          lo1 = min curL nextP
          (trds1, tid1, fl1, dMap1, tMap1, rng6) =
            case isFocused of
              False -> (trds, tid, fl, dMap, tMap, rng5)
              True ->
                let tidNext = tid + 1
                    tr = Trade tidNext nowSec nextP sz side
                    atStep = round (nextP / stockTick stock) :: Int
                    (restSz, dMapA, tMapA, rngA) = ensureRestingSize atStep dMap tMap rng5
                    dMapB = IntMap.insert atStep (max 100.0 (restSz - fromIntegral sz * 0.3)) dMapA
                 in (tr : trds, tidNext, addFlow side sz fl, dMapB, tMapA, rngA)
       in runTrades
            (count - 1)
            isFocused
            nowSec
            stock
            nextP
            hi1
            lo1
            vol1
            turn1
            side
            trds1
            tid1
            fl1
            dMap1
            tMap1
            rng6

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
