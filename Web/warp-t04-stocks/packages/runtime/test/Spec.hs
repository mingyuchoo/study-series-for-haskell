{-# LANGUAGE OverloadedStrings #-}

import Application.Market.Access
  ( MarketAccessRoles (..)
  , MarketAccessService (..)
  , ResolvedMarket (..)
  , mkMarketAccessService
  )
import Application.Market.Control (MarketControlService (..), mkMarketControlService)
import Application.Market.Roles
  ( FeedEvent (..)
  , MarketArchive (..)
  , MarketViewing (..)
  , SaveOutcome (..)
  , SeedSource (..)
  , Viewer (..)
  , ViewerSignal (..)
  )
import Application.Market.Simulation
  ( AdvanceOutcome (..)
  , MarketSimulationService (..)
  , SimulationRoles (..)
  , mkMarketSimulationService
  )

import Control.Concurrent (threadDelay)
import Control.Monad (replicateM)

import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map

import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Record
  ( MarketCheckpoint (..)
  , MarketWriteBatch (..)
  , StoredMarket (..)
  )
import Domain.Market.Simulation (MarketState (..))
import Domain.Market.Types (MarketActivity (..), MarketId (..))
import Domain.SharedKernel (UserId (..))

import Infrastructure.Market.MarketBroadcast (marketFeedFor, newMarketBroadcast)
import Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , marketRuntimeFor
  , withMarketSupervisor
  )
import Infrastructure.Market.MarketViewing (marketViewingFor)

import Numeric.Natural (Natural)

import System.Timeout (timeout)

import Test.Hspec

data StoredEntry = StoredEntry
  { entryOwner :: !MarketOwner
  , entryMarket :: !StoredMarket
  }

data RuntimeEnv = RuntimeEnv
  { envMarkets :: IORef (Map.Map MarketId StoredEntry)
  , envSimulation :: MarketSimulationService
  , envAccess :: MarketAccessService
  , envControl :: MarketControlService
  , envViewing :: MarketViewing
  , envSupervisor :: MarketSupervisor
  }

inMemoryArchive :: IORef (Map.Map MarketId StoredEntry) -> MarketArchive
inMemoryArchive markets =
  MarketArchive
    { findMarket = \owner -> ownedBy owner <$> readIORef markets
    , createMarket = \owner stored ->
        atomicModifyIORef' markets $ \existing ->
          case ownedBy owner existing of
            Just marketId -> (existing, marketId)
            Nothing ->
              let marketId = MarketId (Map.size existing + 1)
               in (Map.insert marketId (StoredEntry owner stored) existing, marketId)
    , loadMarket = \marketId -> fmap entryMarket . Map.lookup marketId <$> readIORef markets
    , saveBatch = \batch ->
        atomicModifyIORef' markets $ \existing ->
          case Map.lookup (batchMarketId batch) existing of
            Nothing -> (existing, MarketMissing)
            Just entry ->
              let market = (entryMarket entry) {storedCheckpoint = batchCheckpoint batch}
               in (Map.insert (batchMarketId batch) entry {entryMarket = market} existing, BatchSaved)
    , saveActivity = \marketId activity ->
        modifyIORef'
          markets
          ( Map.adjust
              (\entry -> entry {entryMarket = (entryMarket entry) {storedActivity = activity}})
              marketId
          )
    }
  where
    ownedBy owner = fmap fst . Map.lookupMin . Map.filter ((== owner) . entryOwner)

withRuntime :: Bool -> Natural -> (RuntimeEnv -> IO a) -> IO a
withRuntime autorun capacity = withRuntimeCadence autorun 20 1 capacity

withRuntimeCadence :: Bool -> Int -> Int -> Natural -> (RuntimeEnv -> IO a) -> IO a
withRuntimeCadence autorun tickIntervalMs batchTicks capacity action = do
  markets <- newIORef Map.empty
  seeds <- newIORef 100
  broadcast <- newMarketBroadcast capacity
  let archive = inMemoryArchive markets
      simulation = mkMarketSimulationService (SimulationRoles archive (marketFeedFor broadcast))
      nextSeed = atomicModifyIORef' seeds (\n -> (n + 1, n))
      settings =
        SupervisorSettings
          { settingsAutorun = autorun
          , settingsIdleGraceMicros = 0
          , settingsTickIntervalMs = tickIntervalMs
          , settingsBatchTicks = batchTicks
          }
  withMarketSupervisor settings simulation broadcast $ \supervisor ->
    action
      RuntimeEnv
        { envMarkets = markets
        , envSimulation = simulation
        , envAccess = mkMarketAccessService (MarketAccessRoles archive (SeedSource nextSeed))
        , envControl = mkMarketControlService (marketRuntimeFor supervisor)
        , envViewing = marketViewingFor supervisor broadcast
        , envSupervisor = supervisor
        }

watch :: RuntimeEnv -> MarketId -> (Viewer -> IO a) -> IO a
watch env marketId = watchMarket (envViewing env) marketId (Just "LUMO")

advanceTimes :: RuntimeEnv -> MarketId -> Int -> MarketState -> IO MarketState
advanceTimes env marketId n st
  | n <= 0 = pure st
  | otherwise = do
      outcome <- advanceMarket (envSimulation env) marketId st
      case outcome of
        Advanced next -> advanceTimes env marketId (n - 1) next
        MarketRemoved -> expectationFailure "market was removed" >> pure st

expectJust :: String -> Maybe a -> IO a
expectJust what = maybe (expectationFailure ("missing " <> what) >> fail what) pure

expectAdvance :: Viewer -> IO Int
expectAdvance viewer = do
  signal <- timeout 2000000 (awaitSignal viewer)
  case signal of
    Just (SignalEvent (MarketEventPublished (MarketAdvanced st _))) -> pure (marketTicks st)
    Just (SignalEvent (TickCostMeasured _)) -> expectAdvance viewer
    _ -> expectationFailure "expected a market tick" >> pure (-1)

awaitClosed :: Viewer -> IO ()
awaitClosed viewer = do
  signal <- awaitSignal viewer
  case signal of
    SignalClosed -> pure ()
    _ -> awaitClosed viewer

savedTicks :: RuntimeEnv -> MarketId -> IO (Maybe Int)
savedTicks env marketId =
  fmap (checkpointTicks . storedCheckpoint . entryMarket) . Map.lookup marketId
    <$> readIORef (envMarkets env)

savedActivity :: RuntimeEnv -> MarketId -> IO (Maybe MarketActivity)
savedActivity env marketId =
  fmap (storedActivity . entryMarket) . Map.lookup marketId <$> readIORef (envMarkets env)

main :: IO ()
main = hspec $ describe "Per-user market runtime (broadcast, supervisor, in-memory archive)" $ do
  it "boots a market for its first viewer and streams committed ticks" $
    withRuntime False 200 $ \env -> do
      market <- resolveMarket (envAccess env) Nothing
      let marketId = resolvedMarketId market
      watch env marketId $ \viewer -> do
        (st0, activity) <- expectJust "snapshot" =<< awaitSnapshot viewer
        activity `shouldBe` Running
        st3 <- advanceTimes env marketId 3 st0
        replicateM 3 (expectAdvance viewer) `shouldReturn` [1, 2, 3]
        savedTicks env marketId `shouldReturn` Just (marketTicks st3)

  it "keeps markets and their viewers isolated" $
    withRuntime False 200 $ \env -> do
      guestMarket <- resolvedMarketId <$> resolveMarket (envAccess env) Nothing
      userMarket <- resolvedMarketId <$> resolveMarket (envAccess env) (Just (UserId 4))
      guestMarket `shouldNotBe` userMarket
      watch env guestMarket $ \guestViewer ->
        watch env userMarket $ \userViewer -> do
          (guestSt, _) <- expectJust "snapshot" =<< awaitSnapshot guestViewer
          _ <- expectJust "snapshot" =<< awaitSnapshot userViewer
          _ <- advanceTimes env guestMarket 2 guestSt
          replicateM 2 (expectAdvance guestViewer) `shouldReturn` [1, 2]
          quiet <- timeout 150000 (awaitSignal userViewer)
          null quiet `shouldBe` True
          let refocus marketId = refocusViewer (envViewing env) marketId (viewerId guestViewer) (Just "NVSM")
          refocus userMarket `shouldReturn` False
          refocus guestMarket `shouldReturn` True
          signal <- timeout 2000000 (awaitSignal guestViewer)
          case signal of
            Just (SignalFocus code) -> code `shouldBe` Just "NVSM"
            _ -> expectationFailure "expected a focus signal"

  it "pauses an owner's market, broadcasts it, and persists the activity" $
    withRuntime False 200 $ \env -> do
      market <- resolveMarket (envAccess env) (Just (UserId 5))
      let marketId = resolvedMarketId market
      watch env marketId $ \viewer -> do
        _ <- expectJust "snapshot" =<< awaitSnapshot viewer
        setMarketActivity (envControl env) market Paused `shouldReturn` Right ()
        signal <- timeout 2000000 (awaitSignal viewer)
        case signal of
          Just (SignalEvent (MarketEventPublished (MarketActivityChanged activity))) ->
            activity `shouldBe` Paused
          _ -> expectationFailure "expected an activity change"
      savedActivity env marketId `shouldReturn` Just Paused

  it "ticks on its own while viewed and stops after the last viewer leaves" $
    withRuntime True 200 $ \env -> do
      marketId <- resolvedMarketId <$> resolveMarket (envAccess env) Nothing
      watch env marketId $ \viewer -> do
        _ <- expectJust "snapshot" =<< awaitSnapshot viewer
        ticks <- replicateM 5 (expectAdvance viewer)
        ticks `shouldSatisfy` (\ts -> and (zipWith (<) ts (drop 1 ts)))
      threadDelay 300000
      stoppedAt <- savedTicks env marketId
      threadDelay 300000
      savedTicks env marketId `shouldReturn` stoppedAt

  it "resyncs a viewer that falls behind" $
    withRuntime False 2 $ \env -> do
      marketId <- resolvedMarketId <$> resolveMarket (envAccess env) Nothing
      watch env marketId $ \viewer -> do
        (st0, _) <- expectJust "snapshot" =<< awaitSnapshot viewer
        _ <- advanceTimes env marketId 5 st0
        signal <- timeout 2000000 (awaitSignal viewer)
        case signal of
          Just (SignalResync st _) -> marketTicks st `shouldBe` 5
          _ -> expectationFailure "expected a resync"

  it "tells viewers a market is unavailable and recovers once it exists" $
    withRuntime False 200 $ \env -> do
      watch env (MarketId 1) $ \viewer -> do
        unavailable <- timeout 2000000 (awaitSnapshot viewer)
        fmap (fmap (marketTicks . fst)) unavailable `shouldBe` Just Nothing
      created <- resolveMarket (envAccess env) Nothing
      resolvedMarketId created `shouldBe` MarketId 1
      watch env (MarketId 1) $ \viewer -> do
        snapshot <- timeout 2000000 (awaitSnapshot viewer)
        fmap (fmap (marketTicks . fst)) snapshot `shouldBe` Just (Just 0)

  it "stops a removed market and closes its viewers" $
    withRuntime True 200 $ \env -> do
      marketId <- resolvedMarketId <$> resolveMarket (envAccess env) (Just (UserId 6))
      watch env marketId $ \viewer -> do
        _ <- expectJust "snapshot" =<< awaitSnapshot viewer
        _ <- expectAdvance viewer
        modifyIORef' (envMarkets env) (Map.delete marketId)
        timeout 3000000 (awaitClosed viewer) `shouldReturn` Just ()
        activeMarketCount (envSupervisor env) `shouldReturn` 0

  it "streams ordered ticks when running with multi-tick batching" $
    withRuntimeCadence True 10 4 200 $ \env -> do
      marketId <- resolvedMarketId <$> resolveMarket (envAccess env) Nothing
      watch env marketId $ \viewer -> do
        _ <- expectJust "snapshot" =<< awaitSnapshot viewer
        ticks <- replicateM 8 (expectAdvance viewer)
        ticks `shouldBe` [1 .. 8]
