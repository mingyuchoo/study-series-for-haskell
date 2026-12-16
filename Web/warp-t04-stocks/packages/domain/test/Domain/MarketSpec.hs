{-# LANGUAGE OverloadedStrings #-}

module Domain.MarketSpec
  ( spec
  ) where

import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Sequence qualified as Seq
import Data.Set qualified as Set

import Domain.Market.Access
  ( AccessError (..)
  , MarketAction (..)
  , MarketOwner (..)
  , authorize
  , ownerFor
  )
import Domain.Market.Query
  ( CandleInterval (..)
  , CandleQuery (..)
  , LimitPolicy (..)
  , QueryError (..)
  , buildCandleQuery
  , candleLimitPolicy
  , clampLimit
  , normalizeStockCode
  , parseInterval
  , parseOptionalInt
  , tradeLimitPolicy
  )
import Domain.Market.Random (mkRng, nextLotSize, nextUniform)
import Domain.Market.Record
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , PulseRecord (..)
  , QuoteRecord (..)
  , absoluteDayIndex
  , checkpointOf
  , closedSessionDayIndex
  , coalesceWriteBatches
  , daysAgoAt
  , restoreMarket
  , toStoredMarket
  , toWriteBatch
  )
import Domain.Market.Session
  ( dailyHistoryWindow
  , isSessionOver
  , openNextSession
  , rollDailyHistory
  , sessionDailyCandle
  )
import Domain.Market.Simulation
  ( MarketState (..)
  , baselineStocks
  , initialMarket
  , knownStockCode
  , listOrderedStocks
  , stepMarket
  , stepMarketBatch
  )
import Domain.Market.Types
  ( Breadth (..)
  , Candle (..)
  , MarketActivity (..)
  , MarketId (..)
  , PulseDelta (..)
  , Quote (..)
  , SessionClose (..)
  , Stock (..)
  , StockMicro (..)
  , TickDelta (..)
  , Trade (..)
  , closeSeconds
  , openSeconds
  , tapeLimit
  , totalIssues
  )
import Domain.MarketFixtures (baselineStock, hasFullBook, runSteps, tradeIdsDescend)
import Domain.SharedKernel (UserId (..))

import Test.Hspec

spec :: Spec
spec = do
  describe "Domain.Market.Random" $ do
    it "is deterministic for the same seed" $ do
      let (u1, r1) = nextUniform (mkRng 42)
          (u2, _) = nextUniform (mkRng 42)
          (lot, _) = nextLotSize r1
      u1 `shouldBe` u2
      u1 `shouldSatisfy` (\v -> v >= 0.0 && v < 1.0)
      (lot `mod` 100) `shouldBe` 0
      lot `shouldSatisfy` (> 0)

  describe "Domain.Market.Simulation" $ do
    it
      "initializes 22 stocks with 120 daily candles, 42 intraday minutes, and 160 breadth issues"
      $ do
        let st = initialMarket 12345
            stocks = listOrderedStocks st
            br = marketBreadth st
        length stocks `shouldBe` 22
        all (\s -> length (stockDays s) == 120) stocks `shouldBe` True
        all (\s -> Seq.length (stockMinutes s) == 42) stocks `shouldBe` True
        (breadthUp br + breadthDown br + breadthFlat br) `shouldBe` totalIssues
        length (marketSectors st) `shouldBe` 6

    it "seeds a full order book, empty tape, and trade flow for every stock" $ do
      let st = initialMarket 12345
      Map.keys (marketMicro st) `shouldBe` Map.keys (marketStocks st)
      all (hasFullBook . microBook) (Map.elems (marketMicro st)) `shouldBe` True
      all (null . microTrades) (Map.elems (marketMicro st)) `shouldBe` True

    it "shares one deterministic stock universe across sessions regardless of live seed" $ do
      marketStocks (initialMarket 1) `shouldBe` baselineStocks
      marketStocks (initialMarket 424242) `shouldBe` baselineStocks
      Map.size baselineStocks `shouldBe` 22

    it "advances clock, preserves quote invariants, and emits pulse every 20 ticks" $ do
      let st0 = initialMarket 99
          (st20, deltas) = runSteps 20 st0
      marketTicks st20 `shouldBe` 20
      marketClock st20 `shouldBe` (marketClock st0 + 20)
      length (filter (\d -> case deltaPulse d of Just _ -> True; Nothing -> False) deltas)
        `shouldBe` 1
      case Map.lookup "NVSM" (marketStocks st20) of
        Nothing -> expectationFailure "NVSM missing"
        Just nvsm -> do
          let q = stockQuote nvsm
          quoteLow q `shouldSatisfy` (<= quoteLast q)
          quoteHigh q `shouldSatisfy` (>= quoteLast q)

    it "is deterministic for the same live seed" $ do
      let (stA, deltasA) = runSteps 60 (initialMarket 2024)
          (stB, deltasB) = runSteps 60 (initialMarket 2024)
      marketStocks stA `shouldBe` marketStocks stB
      marketMicro stA `shouldBe` marketMicro stB
      deltasA `shouldBe` deltasB

    it "maintains order book, tape, and flow for every stock while stepping" $ do
      let (st, deltas) = runSteps 200 (initialMarket 7)
          micros = Map.toList (marketMicro st)
          newTrades = concatMap deltaNewTrades deltas
      Map.keys (marketMicro st) `shouldBe` Map.keys (marketStocks st)
      all (hasFullBook . microBook . snd) micros `shouldBe` True
      all (\(code, m) -> all ((== code) . tradeCode) (microTrades m)) micros `shouldBe` True
      all ((<= tapeLimit) . length . microTrades . snd) micros `shouldBe` True
      any (null . microTrades . snd) micros `shouldBe` False
      all ((`Map.member` marketStocks st) . tradeCode) newTrades `shouldBe` True
      all tradeIdsDescend deltas `shouldBe` True

    it "reports changed books and every stock's flow in tick deltas" $ do
      let (st, deltas) = runSteps 20 (initialMarket 11)
          changedCodes d = [code | (code, _, _) <- deltaQuotes d]
      all (\d -> Map.keysSet (deltaBooks d) == Set.fromList (changedCodes d)) deltas
        `shouldBe` True
      case mapMaybe deltaPulse deltas of
        [pulse] -> Map.keys (pulseFlows pulse) `shouldBe` Map.keys (marketStocks st)
        other -> expectationFailure ("expected one pulse, got " <> show (length other))

    it "rolls into the next session when the clock reaches the close" $ do
      let st0 = (initialMarket 31) {marketClock = closeSeconds - 1}
          (st1, delta) = stepMarket st0
          stocks1 = marketStocks st1
      marketSessionNo st1 `shouldBe` 2
      marketClock st1 `shouldBe` openSeconds
      deltaClock delta `shouldBe` closeSeconds
      case deltaSessionClose delta of
        Nothing -> expectationFailure "expected a session close"
        Just closed -> do
          closedSessionNo closed `shouldBe` 1
          map fst (closedDailyCandles closed) `shouldBe` marketOrder st0
          all
            ( \(code, daily) ->
                fmap (quotePrevClose . stockQuote) (Map.lookup code stocks1) == Just (candleC daily)
            )
            (closedDailyCandles closed)
            `shouldBe` True
      all (Seq.null . stockMinutes) (Map.elems stocks1) `shouldBe` True
      all ((== 0) . quoteVolume . stockQuote) (Map.elems stocks1) `shouldBe` True
      all (hasFullBook . microBook) (Map.elems (marketMicro st1)) `shouldBe` True
      all (null . microTrades) (Map.elems (marketMicro st1)) `shouldBe` True

    it "builds intraday minutes from the opening bell after a rollover" $ do
      let (st1, _) = stepMarket ((initialMarket 31) {marketClock = closeSeconds - 1})
          (st2, deltas) = runSteps 61 st1
          stocks2 = Map.elems (marketStocks st2)
          firstMinute s = case Seq.lookup 0 (stockMinutes s) of
            Just c -> candleT c == openSeconds
            Nothing -> True
      mapMaybe deltaSessionClose deltas `shouldBe` []
      marketClock st2 `shouldBe` openSeconds + 61
      all firstMinute stocks2 `shouldBe` True
      all
        ( \s ->
            let q = stockQuote s
             in quoteLow q <= quoteLast q && quoteLast q <= quoteHigh q
        )
        stocks2
        `shouldBe` True

    it "accepts only listed stock codes as focus" $ do
      let st = initialMarket 5
      knownStockCode st (Just "LUMO") `shouldBe` Just "LUMO"
      knownStockCode st (Just "NOPE") `shouldBe` Nothing
      knownStockCode st Nothing `shouldBe` Nothing

  describe "Domain.Market.Session" $ do
    it "detects the closing bell" $ do
      isSessionOver (closeSeconds - 1) `shouldBe` False
      isSessionOver closeSeconds `shouldBe` True

    it "builds the daily candle from the session quote" $ do
      let stock = baselineStock "ORBX"
          q = stockQuote stock
          daily = sessionDailyCandle stock
      candleT daily `shouldBe` 1
      (candleO daily, candleH daily, candleL daily, candleC daily, candleV daily)
        `shouldBe` (quoteOpen q, quoteHigh q, quoteLow q, quoteLast q, quoteVolume q)
      candleA daily `shouldSatisfy` (\a -> a >= candleL daily && a <= candleH daily)

    it "shifts daily history by one day and keeps the window size" $ do
      let stock = baselineStock "ORBX"
          days = stockDays stock
          daily = sessionDailyCandle stock
          rolled = rollDailyHistory daily days
      length rolled `shouldBe` dailyHistoryWindow
      map candleT rolled `shouldBe` [dailyHistoryWindow, dailyHistoryWindow - 1 .. 1]
      last rolled `shouldBe` daily
      take (dailyHistoryWindow - 1) rolled
        `shouldBe` map (\c -> c {candleT = candleT c + 1}) (drop 1 days)

    it "opens the next session at the previous close with a fresh quote" $ do
      let stock = baselineStock "LUMO"
          (next, daily, _) = openNextSession stock (mkRng 3)
          q = stockQuote next
      quotePrevClose q `shouldBe` candleC daily
      stockAnchor next `shouldBe` candleC daily
      (quoteOpen q, quoteHigh q, quoteLow q) `shouldBe` (quoteLast q, quoteLast q, quoteLast q)
      (quoteVolume q, quoteTurnover q) `shouldBe` (0, 0.0)
      Seq.null (stockMinutes next) `shouldBe` True
      stockDays next `shouldBe` rollDailyHistory daily (stockDays stock)

  describe "Domain.Market.Record" $ do
    it "round-trips the persisted state through restore" $ do
      let (st, _) = runSteps 137 (initialMarket 8)
          stored = toStoredMarket Running st
          restored = restoreMarket stored
      checkpointOf restored `shouldBe` checkpointOf st
      marketStocks restored `shouldBe` marketStocks st
      marketOrder restored `shouldBe` marketOrder st
      Map.map microTrades (marketMicro restored) `shouldBe` Map.map microTrades (marketMicro st)
      Map.map microFlow (marketMicro restored) `shouldBe` Map.map microFlow (marketMicro st)
      all (hasFullBook . microBook) (Map.elems (marketMicro restored)) `shouldBe` True
      toStoredMarket Running restored `shouldBe` stored

    it "restores deterministically from the same stored market" $ do
      let stored = toStoredMarket Paused (fst (runSteps 90 (initialMarket 21)))
          (stA, deltasA) = runSteps 300 (restoreMarket stored)
          (stB, deltasB) = runSteps 300 (restoreMarket stored)
      marketStocks stA `shouldBe` marketStocks stB
      marketMicro stA `shouldBe` marketMicro stB
      deltasA `shouldBe` deltasB

    it "continues a restored market across the session close" $ do
      let st = (initialMarket 8) {marketClock = closeSeconds - 3}
          restored = restoreMarket (toStoredMarket Paused st)
          (continued, deltas) = runSteps 5 restored
      marketSessionNo continued `shouldBe` 2
      marketTicks continued `shouldBe` marketTicks st + 5
      length (mapMaybe deltaSessionClose deltas) `shouldBe` 1
      all (all ((> marketTradeId st) . tradeId) . deltaNewTrades) deltas `shouldBe` True

    it "batches a regular tick without snapshots" $ do
      let (st1, delta) = stepMarket (initialMarket 3)
          batch = toWriteBatch (MarketId 7) st1 delta
      batchMarketId batch `shouldBe` MarketId 7
      batchCheckpoint batch `shouldBe` checkpointOf st1
      batchTickSessionNo batch `shouldBe` 1
      map (\r -> (quoteRecordCode r, quoteRecordQuote r)) (batchQuotes batch)
        `shouldBe` [(code, q) | (code, q, _) <- deltaQuotes delta]
      all
        ( \r ->
            fmap stockAnchor (Map.lookup (quoteRecordCode r) (marketStocks st1))
              == Just (quoteRecordAnchor r)
        )
        (batchQuotes batch)
        `shouldBe` True
      batchMinuteCandles batch `shouldBe` [(code, c) | (code, _, c) <- deltaQuotes delta]
      batchTrades batch `shouldBe` deltaNewTrades delta
      batchBooks batch `shouldBe` Map.empty
      batchFlows batch `shouldBe` Map.empty
      batchPulse batch `shouldBe` Nothing
      batchSessionClose batch `shouldBe` Nothing

    it "snapshots every book, flow, and the pulse once per second" $ do
      let (st20, deltas) = runSteps 20 (initialMarket 3)
          pulseDelta = last deltas
          batch = toWriteBatch (MarketId 1) st20 pulseDelta
      batchBooks batch `shouldBe` Map.map microBook (marketMicro st20)
      batchFlows batch `shouldBe` Map.map microFlow (marketMicro st20)
      Map.size (batchBooks batch) `shouldBe` 22
      case batchPulse batch of
        Nothing -> expectationFailure "expected a pulse record"
        Just pulse -> do
          pulseRecordNo pulse `shouldBe` 1
          pulseRecordClock pulse `shouldBe` deltaClock pulseDelta
          pulseRecordComposite pulse `shouldBe` deltaComposite pulseDelta
          pulseRecordBreadth pulse `shouldBe` marketBreadth st20
          pulseRecordSectors pulse `shouldBe` marketSectors st20

    it "records the closed session and the reopened quotes on the closing tick" $ do
      let (st1, delta) = stepMarket ((initialMarket 31) {marketClock = closeSeconds - 1})
          batch = toWriteBatch (MarketId 2) st1 delta
      batchTickSessionNo batch `shouldBe` 1
      checkpointSessionNo (batchCheckpoint batch) `shouldBe` 2
      batchSessionClose batch `shouldBe` deltaSessionClose delta
      batchQuotes batch
        `shouldBe` [QuoteRecord (stockCode s) (stockAnchor s) (stockQuote s) | s <- listOrderedStocks st1]
      Map.size (batchBooks batch) `shouldBe` 22
      Map.size (batchFlows batch) `shouldBe` 22

    it "converts between relative and absolute daily candle indexes" $ do
      absoluteDayIndex 1 120 `shouldBe` 1
      absoluteDayIndex 1 1 `shouldBe` 120
      absoluteDayIndex 2 1 `shouldBe` closedSessionDayIndex (SessionClose 1 [])
      daysAgoAt 5 (absoluteDayIndex 5 37) `shouldBe` 37

    it "stops a batched step on pulse and session close boundaries" $ do
      let (st18, _) = runSteps 18 (initialMarket 5)
          pulseBurst = stepMarketBatch 5 st18
          closeStart = (initialMarket 5) {marketClock = closeSeconds - 2}
          closeBurst = stepMarketBatch 5 closeStart
      length pulseBurst `shouldBe` 2
      marketTicks (fst (last pulseBurst)) `shouldBe` 20
      length closeBurst `shouldBe` 2
      marketSessionNo (fst (last closeBurst)) `shouldBe` 2

    it "coalesces consecutive write batches without losing trades or snapshots" $ do
      let steps = stepMarketBatch 5 (initialMarket 13)
          batches = [toWriteBatch (MarketId 4) s d | (s, d) <- steps]
          allTrades = concatMap batchTrades (reverse batches)
      case coalesceWriteBatches batches of
        Nothing -> expectationFailure "expected coalesced batch"
        Just merged -> do
          batchCheckpoint merged `shouldBe` batchCheckpoint (last batches)
          batchTrades merged `shouldBe` allTrades
          length (batchQuotes merged) `shouldSatisfy` (<= 22)

  describe "Domain.Market.Access" $ do
    it "maps signed-in users to their own market and visitors to the guest market" $ do
      ownerFor (Just (UserId 42)) `shouldBe` OwnedBy (UserId 42)
      ownerFor Nothing `shouldBe` Guest

    it "lets everyone view but only owners control a market" $ do
      authorize Guest ViewMarket `shouldBe` Right ()
      authorize (OwnedBy (UserId 1)) ViewMarket `shouldBe` Right ()
      authorize (OwnedBy (UserId 1)) ControlMarket `shouldBe` Right ()
      authorize Guest ControlMarket `shouldBe` Left GuestMarketReadOnly

  describe "Domain.Market.Query" $ do
    it "parses candle intervals" $ do
      parseInterval "1m" `shouldBe` Right MinuteCandles
      parseInterval " 1D " `shouldBe` Right DailyCandles
      parseInterval "5m" `shouldBe` Left (UnknownInterval "5m")

    it "clamps limits to the policy range" $ do
      clampLimit tradeLimitPolicy Nothing `shouldBe` limitDefault tradeLimitPolicy
      clampLimit tradeLimitPolicy (Just 0) `shouldBe` 1
      clampLimit tradeLimitPolicy (Just 25) `shouldBe` 25
      clampLimit tradeLimitPolicy (Just 1000000) `shouldBe` limitMax tradeLimitPolicy

    it "normalizes stock codes and rejects malformed ones" $ do
      normalizeStockCode " lumo " `shouldBe` Right "LUMO"
      normalizeStockCode "" `shouldBe` Left (InvalidStockCode "")
      normalizeStockCode "BAD-1" `shouldBe` Left (InvalidStockCode "BAD-1")
      normalizeStockCode "TOOLONGCODE" `shouldBe` Left (InvalidStockCode "TOOLONGCODE")

    it "builds candle queries with defaults and bounds" $ do
      buildCandleQuery "1m" Nothing Nothing Nothing
        `shouldBe` Right (MinuteQuery Nothing (limitDefault candleLimitPolicy))
      buildCandleQuery "1m" (Just 0) Nothing (Just 5) `shouldBe` Right (MinuteQuery (Just 1) 5)
      buildCandleQuery "1d" Nothing (Just (-3)) (Just 999999)
        `shouldBe` Right (DailyQuery 0 (limitMax candleLimitPolicy))
      buildCandleQuery "1d" Nothing (Just 120) Nothing
        `shouldBe` Right (DailyQuery 120 (limitDefault candleLimitPolicy))
      buildCandleQuery "5m" Nothing Nothing Nothing `shouldBe` Left (UnknownInterval "5m")

    it "parses optional integer parameters" $ do
      parseOptionalInt "limit" Nothing `shouldBe` Right Nothing
      parseOptionalInt "limit" (Just " 12 ") `shouldBe` Right (Just 12)
      parseOptionalInt "limit" (Just "abc") `shouldBe` Left (InvalidNumber "limit" "abc")
