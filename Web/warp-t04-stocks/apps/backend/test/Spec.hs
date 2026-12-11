{-# LANGUAGE OverloadedStrings #-}

import Adapters.Repository.MarketQueryAdapter (mkMarketQueryPort)
import Adapters.Repository.MarketRepositoryAdapter (mkMarketRepositoryPort)

import Application.MarketAccessService
  ( MarketAccessService (..)
  , ResolvedMarket (..)
  , mkMarketAccessService
  )
import Application.MarketControlService
  ( MarketControlService (..)
  , mkMarketControlService
  )
import Application.MarketSimulationService
  ( AdvanceOutcome (..)
  , MarketSimulationService (..)
  , mkMarketSimulationService
  )
import Application.Ports
  ( MarketFeedPort (..)
  , MarketQueryPort (..)
  , MarketRepositoryPort (..)
  , MarketRuntimePort (..)
  , MarketUpdate (..)
  , SaveOutcome (..)
  )

import Control.Concurrent
  ( forkIO
  , threadDelay
  )
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (SomeException, bracket, throwIO, try)
import Control.Monad (replicateM, when)
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Numeric.Natural (Natural)
import System.Directory (doesFileExist, getTemporaryDirectory, removeFile)
import System.FilePath ((</>))
import System.Timeout (timeout)

import Data.Aeson (Value (..), decode, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe)
import Data.Sequence qualified as Seq
import Data.Set qualified as Set
import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute, execute_, query_)
import Domain.Auth
  ( AuthError (..)
  , RegisterInput (..)
  , hashPassword
  , validateRegister
  , verifyPassword
  )
import Domain.MarketAccess
  ( AccessError (..)
  , MarketAction (..)
  , MarketOwner (..)
  , authorize
  , ownerFor
  )
import Domain.MarketQuery
  ( CandleInterval (..)
  , CandleQuery (..)
  , FocusView (..)
  , LimitPolicy (..)
  , MarketSnapshot (..)
  , QueryError (..)
  , SessionSummary (..)
  , StockHistory (..)
  , buildCandleQuery
  , candleLimitPolicy
  , clampLimit
  , normalizeStockCode
  , parseInterval
  , parseOptionalInt
  , tradeLimitPolicy
  )

import Domain.MarketRecord
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , PulseRecord (..)
  , QuoteRecord (..)
  , StoredMarket (..)
  , absoluteDayIndex
  , checkpointOf
  , closedSessionDayIndex
  , daysAgoAt
  , restoreMarket
  , toStoredMarket
  , toWriteBatch
  )
import Domain.MarketTypes
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketId (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , SessionClose (..)
  , Stock (..)
  , StockMicro (..)
  , TickDelta (..)
  , Trade (..)
  , bookLevels
  , closeSeconds
  , openSeconds
  , tapeLimit
  , totalIssues
  )
import Domain.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , computeFee
  , validateAndBuildOrder
  )
import Domain.Random (mkRng, nextLotSize, nextUniform)
import Domain.Session
  ( dailyHistoryWindow
  , isSessionOver
  , openNextSession
  , rollDailyHistory
  , sessionDailyCandle
  )
import Domain.Simulation
  ( MarketState (..)
  , baselineStocks
  , initialMarket
  , knownStockCode
  , listOrderedStocks
  , stepMarket
  )

import Flow ((<|))

import Infrastructure.Config.AppConfig (AppConfig (..), defaultConfig)
import Infrastructure.Database.Connection
  ( DbHandle
  , closeDatabase
  , initializeDatabase
  , withReadConnection
  , withWriteConnection
  )
import Infrastructure.Database.Footprint (DatabaseFootprint (..), measureFootprint)
import Infrastructure.Database.GroupCommitWriter (submitWrite, withGroupCommitWriter)
import Infrastructure.Market.MarketBroadcast
  ( BroadcastEvent (..)
  , MarketBroadcast
  , Subscription
  , SubscriptionSignal (..)
  , awaitSignal
  , awaitSnapshot
  , feedPortFor
  , newMarketBroadcast
  , requestFocus
  , subscriptionId
  , withSubscription
  )
import Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , runtimePortFor
  , withActiveMarket
  , withMarketSupervisor
  )
import Infrastructure.Monitoring.StatsReporter (RuntimeStats (..), formatRuntimeStats)

import Lib (withUserApplication)

import Network.HTTP.Types
  ( HeaderName
  , hContentType
  , hCookie
  , methodGet
  , methodPost
  , status200
  , status201
  , status204
  , status400
  , status401
  , status404
  , status409
  )
import Network.HTTP.Types.Header (hSetCookie)
import Network.Wai (Application, Request (..))
import Network.Wai.Test
  ( SRequest (..)
  , SResponse
  , defaultRequest
  , request
  , runSession
  , setPath
  , simpleBody
  , simpleHeaders
  , simpleStatus
  , srequest
  )

import Test.Hspec

main :: IO ()
main = hspec spec

postJson :: ByteString -> [(HeaderName, ByteString)] -> LBS.ByteString -> SRequest
postJson path extraHeaders body =
  SRequest
    { simpleRequest =
        (setPath defaultRequest path)
          { requestMethod = methodPost
          , requestHeaders = (hContentType, "application/json") : extraHeaders
          }
    , simpleRequestBody = body
    }

getWithCookie :: ByteString -> ByteString -> Request
getWithCookie path cookieVal =
  (setPath defaultRequest path)
    { requestMethod = methodGet
    , requestHeaders = [(hCookie, cookieVal)]
    }

extractCookiePair :: [(HeaderName, ByteString)] -> Maybe ByteString
extractCookiePair hdrs =
  case lookup hSetCookie hdrs of
    Nothing -> Nothing
    Just raw -> Just (BS.takeWhile (/= 59) raw)

runSteps :: Int -> MarketState -> (MarketState, [TickDelta])
runSteps n st0 = go n st0 []
  where
    go k st acc
      | k <= 0 = (st, reverse acc)
      | otherwise =
          let (st1, d) = stepMarket st
           in go (k - 1) st1 (d : acc)

withDatabase :: (DbHandle -> IO a) -> IO a
withDatabase =
  bracket (initializeDatabase defaultConfig {dbPath = ":memory:"}) closeDatabase

withMarketRepository :: (DbHandle -> MarketRepositoryPort -> IO a) -> IO a
withMarketRepository action =
  withDatabase <| \db ->
    withGroupCommitWriter db 64 <| \writer ->
      action db (mkMarketRepositoryPort db writer (pure "2026-12-12T00:00:00Z"))

insertUser :: DbHandle -> T.Text -> IO Int
insertUser db name =
  withWriteConnection db <| \conn -> do
    execute conn "INSERT INTO users (name) VALUES (?)" (Only name)
    rows <- query_ conn "SELECT last_insert_rowid()" :: IO [Only Int]
    case rows of
      [Only newId] -> pure newId
      _ -> fail "user insert returned no id"

persistSteps :: MarketRepositoryPort -> MarketId -> Int -> MarketState -> IO MarketState
persistSteps repo marketId n st
  | n <= 0 = pure st
  | otherwise = do
      let (next, delta) = stepMarket st
      repoSaveBatch repo (toWriteBatch marketId next delta) `shouldReturn` BatchSaved
      persistSteps repo marketId (n - 1) next

concurrently :: [IO a] -> IO [Either SomeException a]
concurrently actions = do
  slots <- traverse start actions
  traverse takeMVar slots
  where
    start action = do
      slot <- newEmptyMVar
      _ <- forkIO (try action >>= putMVar slot)
      pure slot

withQueriedMarket
  :: Int -> MarketState -> (MarketQueryPort -> MarketId -> MarketState -> IO a) -> IO a
withQueriedMarket steps st0 action =
  withMarketRepository <| \db repo -> do
    marketId <- repoCreateMarket repo Guest (toStoredMarket True st0)
    st <- persistSteps repo marketId steps st0
    action (mkMarketQueryPort db) marketId st

expectJust :: String -> Maybe a -> IO a
expectJust what = maybe (expectationFailure ("missing " <> what) >> error what) pure

getJson :: ByteString -> Application -> IO SResponse
getJson path = runSession (request (setPath defaultRequest path))

fakeMarketRepo :: MarketRepositoryPort
fakeMarketRepo =
  MarketRepositoryPort
    { repoFindMarket = \_ -> pure Nothing
    , repoCreateMarket = \_ _ -> pure (MarketId 1)
    , repoLoadMarket = \_ -> pure Nothing
    , repoSaveBatch = \_ -> pure BatchSaved
    , repoSaveRunning = \_ _ -> pure ()
    }

data RuntimeEnv = RuntimeEnv
  { envDb :: DbHandle
  , envRepo :: MarketRepositoryPort
  , envBroadcast :: MarketBroadcast
  , envSimulation :: MarketSimulationService
  , envAccess :: MarketAccessService
  , envControl :: MarketControlService
  , envSupervisor :: MarketSupervisor
  }

withRuntime :: Bool -> Natural -> (RuntimeEnv -> IO a) -> IO a
withRuntime autorun capacity action =
  withDatabase <| \db ->
    withGroupCommitWriter db 64 <| \writer -> do
      broadcast <- newMarketBroadcast capacity
      seeds <- newIORef 100
      let repo = mkMarketRepositoryPort db writer (pure "2026-12-12T00:00:00Z")
          simulation = mkMarketSimulationService repo (feedPortFor broadcast)
          nextSeed = atomicModifyIORef' seeds (\n -> (n + 1, n))
          settings = SupervisorSettings {settingsAutorun = autorun, settingsIdleGraceMicros = 0}
      withMarketSupervisor settings simulation broadcast <| \supervisor ->
        action
          RuntimeEnv
            { envDb = db
            , envRepo = repo
            , envBroadcast = broadcast
            , envSimulation = simulation
            , envAccess = mkMarketAccessService repo nextSeed
            , envControl = mkMarketControlService (runtimePortFor supervisor)
            , envSupervisor = supervisor
            }

withViewer :: RuntimeEnv -> MarketId -> (Subscription -> IO a) -> IO a
withViewer env marketId action =
  withActiveMarket (envSupervisor env) marketId <|
    withSubscription (envBroadcast env) marketId (Just "LUMO") action

advanceTimes :: RuntimeEnv -> MarketId -> Int -> MarketState -> IO MarketState
advanceTimes env marketId n st
  | n <= 0 = pure st
  | otherwise = do
      outcome <- advanceMarket (envSimulation env) marketId st
      case outcome of
        Advanced next -> advanceTimes env marketId (n - 1) next
        MarketRemoved -> expectationFailure "market was removed" >> pure st

advancedState :: AdvanceOutcome -> IO MarketState
advancedState (Advanced st) = pure st
advancedState MarketRemoved = fail "market was removed"

isRemoved :: AdvanceOutcome -> Bool
isRemoved MarketRemoved = True
isRemoved (Advanced _) = False

awaitClosed :: Subscription -> IO ()
awaitClosed sub = do
  signal <- awaitSignal sub
  case signal of
    SignalClosed -> pure ()
    _ -> awaitClosed sub

removeIfExists :: FilePath -> IO ()
removeIfExists path = doesFileExist path >>= (`when` removeFile path)

expectAdvance :: Subscription -> IO Int
expectAdvance sub = do
  signal <- timeout 2000000 (awaitSignal sub)
  case signal of
    Just (SignalEvent (UpdateEvent (MarketAdvanced st _))) -> pure (marketTicks st)
    Just (SignalEvent (TickCostEvent _)) -> expectAdvance sub
    _ -> expectationFailure "expected a market tick" >> pure (-1)

savedTicks :: RuntimeEnv -> MarketId -> IO (Maybe Int)
savedTicks env marketId =
  fmap (checkpointTicks . storedCheckpoint) <$> repoLoadMarket (envRepo env) marketId

baselineStock :: T.Text -> Stock
baselineStock code =
  case Map.lookup code baselineStocks of
    Just stock -> stock
    Nothing -> error ("missing baseline stock " <> T.unpack code)

hasFullBook :: OrderBook -> Bool
hasFullBook book =
  case (bookBids book, bookAsks book) of
    (bestBid : _, bestAsk : _) ->
      length (bookBids book) == bookLevels
        && length (bookAsks book) == bookLevels
        && levelPrice bestBid < levelPrice bestAsk
    _ -> False

tradeIdsDescend :: TickDelta -> Bool
tradeIdsDescend delta =
  and (zipWith (>) ids (drop 1 ids))
  where
    ids = map tradeId (deltaNewTrades delta)

spec :: Spec
spec = do
  describe "Domain.Random" <| do
    it "is deterministic for the same seed" <| do
      let (u1, r1) = nextUniform (mkRng 42)
          (u2, _) = nextUniform (mkRng 42)
          (lot, _) = nextLotSize r1
      u1 `shouldBe` u2
      u1 `shouldSatisfy` (\v -> v >= 0.0 && v < 1.0)
      (lot `mod` 100) `shouldBe` 0
      lot `shouldSatisfy` (> 0)

  describe "Domain.Simulation" <| do
    it
      "initializes 22 stocks with 120 daily candles, 42 intraday minutes, and 160 breadth issues"
      <| do
        let st = initialMarket 12345
            stocks = listOrderedStocks st
            br = marketBreadth st
        length stocks `shouldBe` 22
        all (\s -> length (stockDays s) == 120) stocks `shouldBe` True
        all (\s -> Seq.length (stockMinutes s) == 42) stocks `shouldBe` True
        (breadthUp br + breadthDown br + breadthFlat br) `shouldBe` totalIssues
        length (marketSectors st) `shouldBe` 6

    it "seeds a full order book, empty tape, and trade flow for every stock" <| do
      let st = initialMarket 12345
      Map.keys (marketMicro st) `shouldBe` Map.keys (marketStocks st)
      all (hasFullBook . microBook) (Map.elems (marketMicro st)) `shouldBe` True
      all (null . microTrades) (Map.elems (marketMicro st)) `shouldBe` True

    it "shares one deterministic stock universe across sessions regardless of live seed" <| do
      marketStocks (initialMarket 1) `shouldBe` baselineStocks
      marketStocks (initialMarket 424242) `shouldBe` baselineStocks
      Map.size baselineStocks `shouldBe` 22

    it "advances clock, preserves quote invariants, and emits pulse every 20 ticks" <| do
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

    it "is deterministic for the same live seed" <| do
      let (stA, deltasA) = runSteps 60 (initialMarket 2024)
          (stB, deltasB) = runSteps 60 (initialMarket 2024)
      marketStocks stA `shouldBe` marketStocks stB
      marketMicro stA `shouldBe` marketMicro stB
      deltasA `shouldBe` deltasB

    it "maintains order book, tape, and flow for every stock while stepping" <| do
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

    it "reports changed books and every stock's flow in tick deltas" <| do
      let (st, deltas) = runSteps 20 (initialMarket 11)
          changedCodes d = [code | (code, _, _) <- deltaQuotes d]
      all (\d -> Map.keysSet (deltaBooks d) == Set.fromList (changedCodes d)) deltas
        `shouldBe` True
      case mapMaybe deltaPulse deltas of
        [pulse] -> Map.keys (pulseFlows pulse) `shouldBe` Map.keys (marketStocks st)
        other -> expectationFailure ("expected one pulse, got " <> show (length other))

    it "rolls into the next session when the clock reaches the close" <| do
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

    it "builds intraday minutes from the opening bell after a rollover" <| do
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

    it "accepts only listed stock codes as focus" <| do
      let st = initialMarket 5
      knownStockCode st (Just "LUMO") `shouldBe` Just "LUMO"
      knownStockCode st (Just "NOPE") `shouldBe` Nothing
      knownStockCode st Nothing `shouldBe` Nothing

  describe "Domain.Session" <| do
    it "detects the closing bell" <| do
      isSessionOver (closeSeconds - 1) `shouldBe` False
      isSessionOver closeSeconds `shouldBe` True

    it "builds the daily candle from the session quote" <| do
      let stock = baselineStock "ORBX"
          q = stockQuote stock
          daily = sessionDailyCandle stock
      candleT daily `shouldBe` 1
      (candleO daily, candleH daily, candleL daily, candleC daily, candleV daily)
        `shouldBe` (quoteOpen q, quoteHigh q, quoteLow q, quoteLast q, quoteVolume q)
      candleA daily `shouldSatisfy` (\a -> a >= candleL daily && a <= candleH daily)

    it "shifts daily history by one day and keeps the window size" <| do
      let stock = baselineStock "ORBX"
          days = stockDays stock
          daily = sessionDailyCandle stock
          rolled = rollDailyHistory daily days
      length rolled `shouldBe` dailyHistoryWindow
      map candleT rolled `shouldBe` [dailyHistoryWindow, dailyHistoryWindow - 1 .. 1]
      last rolled `shouldBe` daily
      take (dailyHistoryWindow - 1) rolled
        `shouldBe` map (\c -> c {candleT = candleT c + 1}) (drop 1 days)

    it "opens the next session at the previous close with a fresh quote" <| do
      let stock = baselineStock "LUMO"
          (next, daily, _) = openNextSession stock (mkRng 3)
          q = stockQuote next
      quotePrevClose q `shouldBe` candleC daily
      stockAnchor next `shouldBe` candleC daily
      (quoteOpen q, quoteHigh q, quoteLow q) `shouldBe` (quoteLast q, quoteLast q, quoteLast q)
      (quoteVolume q, quoteTurnover q) `shouldBe` (0, 0.0)
      Seq.null (stockMinutes next) `shouldBe` True
      stockDays next `shouldBe` rollDailyHistory daily (stockDays stock)

  describe "Domain.MarketRecord" <| do
    it "round-trips the persisted state through restore" <| do
      let (st, _) = runSteps 137 (initialMarket 8)
          stored = toStoredMarket True st
          restored = restoreMarket stored
      checkpointOf restored `shouldBe` checkpointOf st
      marketStocks restored `shouldBe` marketStocks st
      marketOrder restored `shouldBe` marketOrder st
      Map.map microTrades (marketMicro restored) `shouldBe` Map.map microTrades (marketMicro st)
      Map.map microFlow (marketMicro restored) `shouldBe` Map.map microFlow (marketMicro st)
      all (hasFullBook . microBook) (Map.elems (marketMicro restored)) `shouldBe` True
      toStoredMarket True restored `shouldBe` stored

    it "restores deterministically from the same stored market" <| do
      let stored = toStoredMarket False (fst (runSteps 90 (initialMarket 21)))
          (stA, deltasA) = runSteps 300 (restoreMarket stored)
          (stB, deltasB) = runSteps 300 (restoreMarket stored)
      marketStocks stA `shouldBe` marketStocks stB
      marketMicro stA `shouldBe` marketMicro stB
      deltasA `shouldBe` deltasB

    it "continues a restored market across the session close" <| do
      let st = (initialMarket 8) {marketClock = closeSeconds - 3}
          restored = restoreMarket (toStoredMarket False st)
          (continued, deltas) = runSteps 5 restored
      marketSessionNo continued `shouldBe` 2
      marketTicks continued `shouldBe` marketTicks st + 5
      length (mapMaybe deltaSessionClose deltas) `shouldBe` 1
      all (all ((> marketTradeId st) . tradeId) . deltaNewTrades) deltas `shouldBe` True

    it "batches a regular tick without snapshots" <| do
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

    it "snapshots every book, flow, and the pulse once per second" <| do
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

    it "records the closed session and the reopened quotes on the closing tick" <| do
      let (st1, delta) = stepMarket ((initialMarket 31) {marketClock = closeSeconds - 1})
          batch = toWriteBatch (MarketId 2) st1 delta
      batchTickSessionNo batch `shouldBe` 1
      checkpointSessionNo (batchCheckpoint batch) `shouldBe` 2
      batchSessionClose batch `shouldBe` deltaSessionClose delta
      batchQuotes batch
        `shouldBe` [QuoteRecord (stockCode s) (stockAnchor s) (stockQuote s) | s <- listOrderedStocks st1]
      Map.size (batchBooks batch) `shouldBe` 22
      Map.size (batchFlows batch) `shouldBe` 22

    it "converts between relative and absolute daily candle indexes" <| do
      absoluteDayIndex 1 120 `shouldBe` 1
      absoluteDayIndex 1 1 `shouldBe` 120
      absoluteDayIndex 2 1 `shouldBe` closedSessionDayIndex (SessionClose 1 [])
      daysAgoAt 5 (absoluteDayIndex 5 37) `shouldBe` 37

  describe "Domain.MarketAccess" <| do
    it "maps signed-in users to their own market and visitors to the guest market" <| do
      ownerFor (Just 42) `shouldBe` OwnedBy 42
      ownerFor Nothing `shouldBe` Guest

    it "lets everyone view but only owners control a market" <| do
      authorize Guest ViewMarket `shouldBe` Right ()
      authorize (OwnedBy 1) ViewMarket `shouldBe` Right ()
      authorize (OwnedBy 1) ControlMarket `shouldBe` Right ()
      authorize Guest ControlMarket `shouldBe` Left GuestMarketReadOnly

  describe "Domain.MarketQuery" <| do
    it "parses candle intervals" <| do
      parseInterval "1m" `shouldBe` Right MinuteCandles
      parseInterval " 1D " `shouldBe` Right DailyCandles
      parseInterval "5m" `shouldBe` Left (UnknownInterval "5m")

    it "clamps limits to the policy range" <| do
      clampLimit tradeLimitPolicy Nothing `shouldBe` limitDefault tradeLimitPolicy
      clampLimit tradeLimitPolicy (Just 0) `shouldBe` 1
      clampLimit tradeLimitPolicy (Just 25) `shouldBe` 25
      clampLimit tradeLimitPolicy (Just 1000000) `shouldBe` limitMax tradeLimitPolicy

    it "normalizes stock codes and rejects malformed ones" <| do
      normalizeStockCode " lumo " `shouldBe` Right "LUMO"
      normalizeStockCode "" `shouldBe` Left (InvalidStockCode "")
      normalizeStockCode "BAD-1" `shouldBe` Left (InvalidStockCode "BAD-1")
      normalizeStockCode "TOOLONGCODE" `shouldBe` Left (InvalidStockCode "TOOLONGCODE")

    it "builds candle queries with defaults and bounds" <| do
      buildCandleQuery "1m" Nothing Nothing Nothing
        `shouldBe` Right (MinuteQuery Nothing (limitDefault candleLimitPolicy))
      buildCandleQuery "1m" (Just 0) Nothing (Just 5) `shouldBe` Right (MinuteQuery (Just 1) 5)
      buildCandleQuery "1d" Nothing (Just (-3)) (Just 999999)
        `shouldBe` Right (DailyQuery 0 (limitMax candleLimitPolicy))
      buildCandleQuery "1d" Nothing (Just 120) Nothing
        `shouldBe` Right (DailyQuery 120 (limitDefault candleLimitPolicy))
      buildCandleQuery "5m" Nothing Nothing Nothing `shouldBe` Left (UnknownInterval "5m")

    it "parses optional integer parameters" <| do
      parseOptionalInt "limit" Nothing `shouldBe` Right Nothing
      parseOptionalInt "limit" (Just " 12 ") `shouldBe` Right (Just 12)
      parseOptionalInt "limit" (Just "abc") `shouldBe` Left (InvalidNumber "limit" "abc")

  describe "MarketRepositoryAdapter (SQLite)" <| do
    it "creates one market per owner and finds it again" <| do
      withMarketRepository <| \db repo -> do
        userId <- insertUser db "alice"
        let stored = toStoredMarket True (initialMarket 1)
        guestId <- repoCreateMarket repo Guest stored
        ownedId <- repoCreateMarket repo (OwnedBy userId) stored
        ownedAgain <- repoCreateMarket repo (OwnedBy userId) stored
        guestAgain <- repoCreateMarket repo Guest stored
        ownedId `shouldNotBe` guestId
        ownedAgain `shouldBe` ownedId
        guestAgain `shouldBe` guestId
        repoFindMarket repo (OwnedBy userId) `shouldReturn` Just ownedId
        repoFindMarket repo Guest `shouldReturn` Just guestId
        repoFindMarket repo (OwnedBy (userId + 1)) `shouldReturn` Nothing

    it "round-trips a freshly seeded market" <| do
      withMarketRepository <| \_ repo -> do
        let stored = toStoredMarket True (initialMarket 5)
        marketId <- repoCreateMarket repo Guest stored
        repoLoadMarket repo marketId `shouldReturn` Just stored

    it "reloads exactly what the live market had at a pulse tick" <| do
      withMarketRepository <| \_ repo -> do
        let st0 = initialMarket 9
        marketId <- repoCreateMarket repo Guest (toStoredMarket True st0)
        st40 <- persistSteps repo marketId 40 st0
        repoLoadMarket repo marketId `shouldReturn` Just (toStoredMarket True st40)

    it "persists the session close and reopens the next session" <| do
      withMarketRepository <| \db repo -> do
        let st0 = (initialMarket 31) {marketClock = closeSeconds - 2}
        marketId <- repoCreateMarket repo Guest (toStoredMarket False st0)
        st2 <- persistSteps repo marketId 2 st0
        marketSessionNo st2 `shouldBe` 2
        repoLoadMarket repo marketId `shouldReturn` Just (toStoredMarket False st2)
        sessions <-
          withReadConnection db <| \conn ->
            query_
              conn
              "SELECT session_no, closed_at IS NOT NULL FROM market_sessions ORDER BY session_no"
              :: IO [(Int, Bool)]
        sessions `shouldBe` [(1, True), (2, False)]
        dailyCount <-
          withReadConnection db <| \conn ->
            query_ conn "SELECT COUNT(*) FROM candles_daily WHERE day_index = 121" :: IO [Only Int]
        dailyCount `shouldBe` [Only 22]

    it "keeps markets isolated from each other" <| do
      withMarketRepository <| \db repo -> do
        userId <- insertUser db "bob"
        let storedB = toStoredMarket True (initialMarket 2)
        marketA <- repoCreateMarket repo Guest (toStoredMarket True (initialMarket 1))
        marketB <- repoCreateMarket repo (OwnedBy userId) storedB
        _ <- persistSteps repo marketA 25 (initialMarket 1)
        repoLoadMarket repo marketB `shouldReturn` Just storedB

    it "saves the running flag" <| do
      withMarketRepository <| \_ repo -> do
        let stored = toStoredMarket True (initialMarket 4)
        marketId <- repoCreateMarket repo Guest stored
        repoSaveRunning repo marketId False
        fmap storedRunning <$> repoLoadMarket repo marketId `shouldReturn` Just False

    it "deletes a user's market data together with the user" <| do
      withMarketRepository <| \db repo -> do
        userId <- insertUser db "carol"
        marketId <- repoCreateMarket repo (OwnedBy userId) (toStoredMarket True (initialMarket 3))
        _ <- persistSteps repo marketId 20 (initialMarket 3)
        withWriteConnection db <| \conn -> execute conn "DELETE FROM users WHERE id = ?" (Only userId)
        repoFindMarket repo (OwnedBy userId) `shouldReturn` Nothing
        remaining <-
          withReadConnection db <| \conn ->
            query_
              conn
              "SELECT (SELECT COUNT(*) FROM quotes) + (SELECT COUNT(*) FROM trades) \
              \+ (SELECT COUNT(*) FROM candles_minute) + (SELECT COUNT(*) FROM sector_means)"
              :: IO [Only Int]
        remaining `shouldBe` [Only 0]

  describe "GroupCommitWriter" <| do
    it "commits concurrent writes and fails only the broken one" <| do
      withDatabase <| \db ->
        withGroupCommitWriter db 8 <| \writer -> do
          withWriteConnection db <| \conn ->
            execute_ conn "CREATE TABLE gc_probe (id INTEGER PRIMARY KEY)"
          let insertProbe n conn = execute conn "INSERT INTO gc_probe (id) VALUES (?)" (Only n)
              brokenWrite conn = execute_ conn "INSERT INTO missing_table VALUES (1)"
          outcomes <-
            concurrently
              ( map (submitWrite writer . insertProbe) [1 .. 30 :: Int]
                  <> [submitWrite writer brokenWrite]
              )
          length [() | Right () <- outcomes] `shouldBe` 30
          length [() | Left _ <- outcomes] `shouldBe` 1
          withReadConnection db (`query_` "SELECT COUNT(*) FROM gc_probe")
            `shouldReturn` [Only (30 :: Int)]

    it "returns the action's result to the caller" <| do
      withDatabase <| \db ->
        withGroupCommitWriter db 8 <| \writer ->
          submitWrite writer (\conn -> query_ conn "SELECT 41 + 1" :: IO [Only Int])
            `shouldReturn` [Only 42]

    it "reports a batch for a deleted market as missing and writes nothing" <| do
      withMarketRepository <| \db repo -> do
        let st0 = initialMarket 4
        marketId <- repoCreateMarket repo Guest (toStoredMarket True st0)
        withWriteConnection db <| \conn -> execute_ conn "DELETE FROM markets"
        let (next, delta) = stepMarket st0
        repoSaveBatch repo (toWriteBatch marketId next delta) `shouldReturn` MarketMissing
        repoLoadMarket repo marketId `shouldReturn` Nothing

  describe "MarketQueryAdapter (SQLite)" <| do
    it "serves the persisted market as a snapshot" <| do
      withQueriedMarket 40 (initialMarket 9) <| \port marketId st -> do
        snap <- expectJust "snapshot" =<< querySnapshot port marketId
        snapshotTicks snap `shouldBe` 40
        snapshotSessionNo snap `shouldBe` 1
        snapshotRunning snap `shouldBe` True
        snapshotComposite snap `shouldBe` marketComposite st
        snapshotStocks snap `shouldBe` listOrderedStocks st

    it "serves stock history and candle ranges from SQLite" <| do
      withQueriedMarket 40 (initialMarket 9) <| \port marketId st -> do
        stock <- expectJust "stock" (Map.lookup "LUMO" (marketStocks st))
        history <- expectJust "history" =<< queryStockHistory port marketId "LUMO"
        historyDays history `shouldBe` stockDays stock
        historyMinutes history `shouldBe` toList (stockMinutes stock)
        length (historyDays history) `shouldBe` 120
        queryCandles port marketId "LUMO" (DailyQuery 0 5)
          `shouldReturn` Just (drop 115 (stockDays stock))
        queryCandles port marketId "LUMO" (DailyQuery 120 10) `shouldReturn` Just []
        queryCandles port marketId "LUMO" (MinuteQuery Nothing 400)
          `shouldReturn` Just (toList (stockMinutes stock))

    it "pages trades newest first with a cursor" <| do
      withQueriedMarket 40 (initialMarket 9) <| \port marketId _ -> do
        firstPage <- expectJust "trades" =<< queryTrades port marketId "LUMO" Nothing 5
        length firstPage `shouldBe` 5
        let ids = map tradeId firstPage
        ids `shouldBe` reverse (Set.toAscList (Set.fromList ids))
        nextPage <- expectJust "trades" =<< queryTrades port marketId "LUMO" (Just (last ids)) 5
        nextPage `shouldSatisfy` all ((< last ids) . tradeId)

    it "serves the focus view saved at the last pulse" <| do
      withQueriedMarket 40 (initialMarket 9) <| \port marketId st -> do
        micro <- expectJust "micro" (Map.lookup "LUMO" (marketMicro st))
        view <- expectJust "focus" =<< queryFocus port marketId "LUMO"
        focusBook view `shouldBe` Just (microBook micro)
        focusFlow view `shouldBe` Just (microFlow micro)
        focusTrades view `shouldBe` microTrades micro

    it "serves pulses oldest first with their sector means" <| do
      withQueriedMarket 40 (initialMarket 9) <| \port marketId st -> do
        pulses <- expectJust "pulses" =<< queryPulses port marketId Nothing 300
        map pulseRecordNo pulses `shouldBe` [1, 2]
        map (length . pulseRecordSectors) pulses `shouldBe` [6, 6]
        map pulseRecordComposite (drop 1 pulses) `shouldBe` [marketComposite st]
        fmap (map pulseRecordNo) <$> queryPulses port marketId Nothing 1 `shouldReturn` Just [2]

    it "answers Nothing for unknown markets and stocks" <| do
      withQueriedMarket 1 (initialMarket 9) <| \port marketId _ -> do
        querySnapshot port (MarketId 999) >>= (`shouldSatisfy` null)
        queryStockHistory port marketId "ZZZZ" >>= (`shouldSatisfy` null)
        queryFocus port marketId "ZZZZ" >>= (`shouldSatisfy` null)
        queryTrades port marketId "ZZZZ" Nothing 5 >>= (`shouldSatisfy` null)

    it "keeps closed sessions queryable after a rollover" <| do
      let st0 = (initialMarket 31) {marketClock = closeSeconds - 2}
      withQueriedMarket 2 st0 <| \port marketId st -> do
        sessions <- expectJust "sessions" =<< querySessions port marketId
        map summarySessionNo sessions `shouldBe` [1, 2]
        map summaryDayIndex sessions `shouldBe` [121, 122]
        map (isJust . summaryClosedAt) sessions `shouldBe` [True, False]
        closedMinutes <-
          expectJust "minutes" =<< queryCandles port marketId "LUMO" (MinuteQuery (Just 1) 400)
        closedMinutes `shouldSatisfy` (not . null)
        stock <- expectJust "stock" (Map.lookup "LUMO" (marketStocks st))
        queryCandles port marketId "LUMO" (MinuteQuery Nothing 400)
          `shouldReturn` Just (toList (stockMinutes stock))
        queryCandles port marketId "LUMO" (DailyQuery 0 1)
          `shouldReturn` Just (drop 119 (stockDays stock))
        fmap historyDays <$> queryStockHistory port marketId "LUMO"
          `shouldReturn` Just (stockDays stock)

  describe "Operations monitoring" <| do
    it "formats runtime stats as one log line" <| do
      formatRuntimeStats
        RuntimeStats
          { statsFootprint =
              DatabaseFootprint
                { footprintFileBytes = 3 * 1024 * 1024
                , footprintFreeBytes = 512 * 1024
                , footprintWalBytes = 0
                }
          , statsActiveMarkets = 2
          }
        `shouldBe` "stats db=3.0MB free=0.5MB wal=0.0MB active_markets=2"

    it "measures the footprint of a file database" <| do
      dir <- getTemporaryDirectory
      let path = dir </> "warp-stocks-footprint-test.db"
      removeIfExists path
      footprint <-
        bracket
          (initializeDatabase defaultConfig {dbPath = path})
          closeDatabase
          (`measureFootprint` path)
      footprintFileBytes footprint `shouldSatisfy` (> 0)
      footprintWalBytes footprint `shouldSatisfy` (>= 0)
      traverse_ removeIfExists [path, path <> "-wal", path <> "-shm"]

  describe "Market application services (fake ports)" <| do
    it "creates a market on first access and reuses it afterwards" <| do
      created <- newIORef (0 :: Int)
      markets <- newIORef []
      let repo =
            fakeMarketRepo
              { repoFindMarket = \owner -> lookup owner <$> readIORef markets
              , repoCreateMarket = \owner _ -> do
                  n <- atomicModifyIORef' created (\c -> (c + 1, c + 1))
                  modifyIORef' markets ((owner, MarketId n) :)
                  pure (MarketId n)
              }
          access = mkMarketAccessService repo (pure 7)
      first <- resolveMarket access (Just 5)
      second <- resolveMarket access (Just 5)
      guest <- resolveMarket access Nothing
      second `shouldBe` first
      resolvedOwner first `shouldBe` OwnedBy 5
      resolvedOwner guest `shouldBe` Guest
      readIORef created `shouldReturn` 2

    it "publishes a tick only after it has been saved" <| do
      events <- newIORef ([] :: [String])
      failSaves <- newIORef False
      let repo =
            fakeMarketRepo
              { repoSaveBatch = \_ -> do
                  failing <- readIORef failSaves
                  case failing of
                    True -> throwIO (userError "disk full")
                    False -> modifyIORef' events ("saved" :) >> pure BatchSaved
              }
          feed = MarketFeedPort (\_ _ -> modifyIORef' events ("published" :))
          simulation = mkMarketSimulationService repo feed
      st1 <- advancedState =<< advanceMarket simulation (MarketId 1) (initialMarket 3)
      marketTicks st1 `shouldBe` 1
      reverse <$> readIORef events `shouldReturn` ["saved", "published"]
      modifyIORef' failSaves (const True)
      outcome <-
        try (advanceMarket simulation (MarketId 1) st1 >>= advancedState)
          :: IO (Either SomeException MarketState)
      either (const True) (const False) outcome `shouldBe` True
      reverse <$> readIORef events `shouldReturn` ["saved", "published"]

    it "reports a removed market without publishing anything" <| do
      published <- newIORef (0 :: Int)
      let repo = fakeMarketRepo {repoSaveBatch = \_ -> pure MarketMissing}
          feed = MarketFeedPort (\_ _ -> modifyIORef' published (+ 1))
          simulation = mkMarketSimulationService repo feed
      outcome <- advanceMarket simulation (MarketId 1) (initialMarket 3)
      isRemoved outcome `shouldBe` True
      readIORef published `shouldReturn` 0

    it "lets only the owner pause a market" <| do
      calls <- newIORef []
      let control =
            mkMarketControlService
              (MarketRuntimePort (\marketId running -> modifyIORef' calls ((marketId, running) :)))
      setMarketRunning control (ResolvedMarket (MarketId 1) Guest) False
        `shouldReturn` Left GuestMarketReadOnly
      setMarketRunning control (ResolvedMarket (MarketId 2) (OwnedBy 9)) False
        `shouldReturn` Right ()
      readIORef calls `shouldReturn` [(MarketId 2, False)]

  describe "Per-user market runtime (SQLite, broadcast, supervisor)" <| do
    it "boots a market for its first viewer and streams committed ticks" <| do
      withRuntime False 200 <| \env -> do
        market <- resolveMarket (envAccess env) Nothing
        let marketId = resolvedMarketId market
        withViewer env marketId <| \sub -> do
          (st0, running) <- expectJust "snapshot" =<< awaitSnapshot sub
          running `shouldBe` True
          st3 <- advanceTimes env marketId 3 st0
          ticks <- replicateM 3 (expectAdvance sub)
          ticks `shouldBe` [1, 2, 3]
          fmap (checkpointTicks . storedCheckpoint) <$> repoLoadMarket (envRepo env) marketId
            `shouldReturn` Just (marketTicks st3)

    it "keeps markets and their viewers isolated" <| do
      withRuntime False 200 <| \env -> do
        userId <- insertUser (envDb env) "dana"
        guestMarket <- resolvedMarketId <$> resolveMarket (envAccess env) Nothing
        userMarket <- resolvedMarketId <$> resolveMarket (envAccess env) (Just userId)
        guestMarket `shouldNotBe` userMarket
        withViewer env guestMarket <| \guestSub ->
          withViewer env userMarket <| \userSub -> do
            (guestSt, _) <- expectJust "snapshot" =<< awaitSnapshot guestSub
            _ <- expectJust "snapshot" =<< awaitSnapshot userSub
            _ <- advanceTimes env guestMarket 2 guestSt
            replicateM 2 (expectAdvance guestSub) `shouldReturn` [1, 2]
            quiet <- timeout 150000 (awaitSignal userSub)
            null quiet `shouldBe` True
            requestFocus (envBroadcast env) userMarket (subscriptionId guestSub) (Just "NVSM")
              `shouldReturn` False
            requestFocus (envBroadcast env) guestMarket (subscriptionId guestSub) (Just "NVSM")
              `shouldReturn` True
            signal <- timeout 2000000 (awaitSignal guestSub)
            case signal of
              Just (SignalFocus code) -> code `shouldBe` Just "NVSM"
              _ -> expectationFailure "expected a focus signal"

    it "pauses an owner's market, broadcasts it, and persists the flag" <| do
      withRuntime False 200 <| \env -> do
        userId <- insertUser (envDb env) "erin"
        market <- resolveMarket (envAccess env) (Just userId)
        let marketId = resolvedMarketId market
        withViewer env marketId <| \sub -> do
          _ <- expectJust "snapshot" =<< awaitSnapshot sub
          setMarketRunning (envControl env) market False `shouldReturn` Right ()
          signal <- timeout 2000000 (awaitSignal sub)
          case signal of
            Just (SignalEvent (UpdateEvent (MarketRunningChanged running))) -> running `shouldBe` False
            _ -> expectationFailure "expected a running change"
        fmap storedRunning <$> repoLoadMarket (envRepo env) marketId `shouldReturn` Just False

    it "ticks on its own while viewed and stops after the last viewer leaves" <| do
      withRuntime True 200 <| \env -> do
        market <- resolveMarket (envAccess env) Nothing
        let marketId = resolvedMarketId market
        withViewer env marketId <| \sub -> do
          _ <- expectJust "snapshot" =<< awaitSnapshot sub
          ticks <- replicateM 5 (expectAdvance sub)
          ticks `shouldSatisfy` (\ts -> and (zipWith (<) ts (drop 1 ts)))
        threadDelay 300000
        stoppedAt <- savedTicks env marketId
        threadDelay 300000
        savedTicks env marketId `shouldReturn` stoppedAt

    it "resyncs a viewer that falls behind" <| do
      withRuntime False 2 <| \env -> do
        market <- resolveMarket (envAccess env) Nothing
        let marketId = resolvedMarketId market
        withViewer env marketId <| \sub -> do
          (st0, _) <- expectJust "snapshot" =<< awaitSnapshot sub
          _ <- advanceTimes env marketId 5 st0
          signal <- timeout 2000000 (awaitSignal sub)
          case signal of
            Just (SignalResync st _) -> marketTicks st `shouldBe` 5
            _ -> expectationFailure "expected a resync"

    it "tells viewers a market is unavailable and recovers once it exists" <| do
      withRuntime False 200 <| \env -> do
        withViewer env (MarketId 1) <| \sub -> do
          unavailable <- timeout 2000000 (awaitSnapshot sub)
          fmap (fmap (marketTicks . fst)) unavailable `shouldBe` Just Nothing
        created <- resolveMarket (envAccess env) Nothing
        resolvedMarketId created `shouldBe` MarketId 1
        withViewer env (MarketId 1) <| \sub -> do
          snapshot <- timeout 2000000 (awaitSnapshot sub)
          fmap (fmap (marketTicks . fst)) snapshot `shouldBe` Just (Just 0)

    it "stops a deleted user's market and closes its viewers" <| do
      withRuntime True 200 <| \env -> do
        userId <- insertUser (envDb env) "frank"
        market <- resolveMarket (envAccess env) (Just userId)
        let marketId = resolvedMarketId market
        withViewer env marketId <| \sub -> do
          _ <- expectJust "snapshot" =<< awaitSnapshot sub
          _ <- expectAdvance sub
          withWriteConnection (envDb env) <| \conn ->
            execute conn "DELETE FROM users WHERE id = ?" (Only userId)
          timeout 3000000 (awaitClosed sub) `shouldReturn` Just ()
          activeMarketCount (envSupervisor env) `shouldReturn` 0

  describe "Domain.Order" <| do
    it "computes fee with $1 minimum and builds valid buy and sell orders" <| do
      computeFee 1000.0 `shouldBe` 1.0
      abs (computeFee 100000.0 - 30.0) `shouldSatisfy` (< 1e-9)
      let req = OrderRequest "ORBX" Buy 50.0 500
      case validateAndBuildOrder (Just 1) "2026-12-11T00:00:00Z" req of
        Left err -> expectationFailure (show err)
        Right ord -> do
          orderEstimatedCost ord `shouldBe` 25000.0
          abs (orderFee ord - 7.5) `shouldSatisfy` (< 1e-9)
          abs (orderTotalAmount ord - 25007.5) `shouldSatisfy` (< 1e-9)

    it "rejects unknown symbols and non-positive inputs" <| do
      validateAndBuildOrder Nothing "t" (OrderRequest "NOPE" Buy 10.0 100)
        `shouldBe` Left UnknownStockCode
      validateAndBuildOrder Nothing "t" (OrderRequest "ORBX" Buy 0.0 100)
        `shouldBe` Left InvalidLimitPrice
      validateAndBuildOrder Nothing "t" (OrderRequest "ORBX" Buy 10.0 0)
        `shouldBe` Left InvalidQuantity

  describe "Domain.Auth" <| do
    it "validates registration input and verifies PBKDF2-SHA256 passwords" <| do
      validateRegister (RegisterInput "" "a@b.com" "secret1") `shouldBe` Left EmptyName
      validateRegister (RegisterInput "Ada" "bad-email" "secret1") `shouldBe` Left InvalidEmail
      validateRegister (RegisterInput "Ada" "a@b.com" "123") `shouldBe` Left WeakPassword
      let hashed = hashPassword "random-salt" "super-secret"
      verifyPassword "random-salt" hashed "super-secret" `shouldBe` True
      verifyPassword "random-salt" hashed "wrong-pass" `shouldBe` False

  describe "HTTP API integration" <| do
    it "keeps /api/users working for existing CRUD behavior" <| do
      withUserApplication ":memory:" $ \application -> do
        resp <- runSession (request (setPath defaultRequest "/api/users")) application
        simpleStatus resp `shouldBe` status200
        simpleBody resp `shouldBe` "[]"

    it "supports signup, duplicate rejection, login, me, logout, and per-user SQLite orders" <| do
      withUserApplication ":memory:" $ \application -> do
        regResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/register"
                  []
                  ( encode
                      ( object
                          [ "name" .= ("Ada" :: String)
                          , "email" .= ("ada@example.com" :: String)
                          , "password" .= ("secret123" :: String)
                          ]
                      )
                  )
            )
            application
        simpleStatus regResp `shouldBe` status201
        cookieHdr <- case extractCookiePair (simpleHeaders regResp) of
          Just c -> pure c
          Nothing -> expectationFailure "Missing Set-Cookie" >> pure ""

        dupResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/register"
                  []
                  ( encode
                      ( object
                          [ "name" .= ("Ada2" :: String)
                          , "email" .= ("ada@example.com" :: String)
                          , "password" .= ("secret123" :: String)
                          ]
                      )
                  )
            )
            application
        simpleStatus dupResp `shouldBe` status409

        meResp <- runSession (request (getWithCookie "/api/auth/me" cookieHdr)) application
        simpleStatus meResp `shouldBe` status200

        orderResp <-
          runSession
            ( srequest $
                postJson
                  "/api/orders"
                  [(hCookie, cookieHdr)]
                  ( encode
                      ( object
                          [ "code" .= ("ORBX" :: String)
                          , "side" .= ("buy" :: String)
                          , "limitPrice" .= (48.2 :: Double)
                          , "quantity" .= (500 :: Int)
                          ]
                      )
                  )
            )
            application
        simpleStatus orderResp `shouldBe` status201

        ordersResp <- runSession (request (getWithCookie "/api/orders" cookieHdr)) application
        simpleStatus ordersResp `shouldBe` status200
        case decode (simpleBody ordersResp) :: Maybe [Value] of
          Just [_] -> pure ()
          other -> expectationFailure ("Expected 1 saved order, got: " <> show other)

        guestOrders <- runSession (request (setPath defaultRequest "/api/orders")) application
        simpleStatus guestOrders `shouldBe` status200
        simpleBody guestOrders `shouldBe` "[]"

        logoutResp <-
          runSession
            (srequest (postJson "/api/auth/logout" [(hCookie, cookieHdr)] LBS.empty))
            application
        simpleStatus logoutResp `shouldBe` status204

        meAfter <- runSession (request (getWithCookie "/api/auth/me" cookieHdr)) application
        simpleStatus meAfter `shouldBe` status401

        loginResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/login"
                  []
                  ( encode
                      (object ["email" .= ("ada@example.com" :: String), "password" .= ("secret123" :: String)])
                  )
            )
            application
        simpleStatus loginResp `shouldBe` status200

    it "serves market queries for the requester's market" <| do
      withUserApplication ":memory:" $ \application -> do
        snapshot <- getJson "/api/market/snapshot" application
        simpleStatus snapshot `shouldBe` status200
        let fields = decode (simpleBody snapshot) :: Maybe (Map.Map T.Text Value)
        (Map.lookup "owner" =<< fields) `shouldBe` Just (String "guest")
        (Map.lookup "ticks" =<< fields) `shouldBe` Just (Number 0)
        sessions <- getJson "/api/market/sessions" application
        simpleStatus sessions `shouldBe` status200
        fmap length (decode (simpleBody sessions) :: Maybe [Value]) `shouldBe` Just 1
        candles <- getJson "/api/stocks/LUMO/candles?interval=1d&limit=7" application
        simpleStatus candles `shouldBe` status200
        fmap length (decode (simpleBody candles) :: Maybe [Value]) `shouldBe` Just 7
        focusView <- getJson "/api/stocks/lumo/focus" application
        simpleStatus focusView `shouldBe` status200

    it "rejects malformed market queries and reports unknown stocks" <| do
      withUserApplication ":memory:" $ \application -> do
        simpleStatus <$> getJson "/api/stocks/LUMO/candles?interval=5m" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/LUMO/trades?limit=abc" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/BAD-CODE/history" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/ZZZZ/focus" application
          `shouldReturn` status404

    it "serves stock 120d history JSON" <| do
      withUserApplication ":memory:" $ \application -> do
        resp <-
          runSession (request (setPath defaultRequest "/api/stocks/ORBX/history")) application
        simpleStatus resp `shouldBe` status200
        case decode (simpleBody resp) :: Maybe Value of
          Just _ -> pure ()
          Nothing -> expectationFailure "Invalid history JSON"
