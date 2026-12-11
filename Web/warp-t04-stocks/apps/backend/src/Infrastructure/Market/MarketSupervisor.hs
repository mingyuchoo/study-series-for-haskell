module Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , runtimePortFor
  , withActiveMarket
  , withMarketSupervisor
  ) where

import Application.MarketSimulationService
  ( AdvanceOutcome (..)
  , BootedMarket (..)
  , MarketSimulationService (..)
  )
import Application.Ports (MarketRuntimePort (..))

import Control.Applicative ((<|>))
import Control.Concurrent (ThreadId, forkIO, killThread, threadDelay)
import Control.Concurrent.MVar
  ( MVar
  , isEmptyMVar
  , modifyMVar_
  , newEmptyMVar
  , newMVar
  , putMVar
  , readMVar
  , swapMVar
  , withMVar
  )
import Control.Concurrent.STM
  ( TQueue
  , atomically
  , check
  , newTQueueIO
  , readTQueue
  , readTVar
  , registerDelay
  , writeTQueue
  )
import Control.Exception (bracket_, evaluate, finally, onException)

import Data.Foldable (for_, traverse_)
import Data.Map.Strict qualified as Map
import Data.Word (Word64)

import Domain.MarketTypes (MarketId, tickMs, ticksPerSecond)
import Domain.Simulation (MarketState (..))

import GHC.Clock (getMonotonicTimeNSec)

import Infrastructure.Concurrent (trySync)
import Infrastructure.Market.MarketBroadcast
  ( MarketBroadcast
  , closeMarket
  , forgetMarket
  , prepareMarket
  , publishTickCost
  )

import System.IO (hPutStrLn, stderr)

data SupervisorSettings = SupervisorSettings
  { settingsAutorun :: !Bool
  , settingsIdleGraceMicros :: !Int
  }

data RunnerCommand
  = RunnerSetRunning !Bool
  | RunnerStop

data ActiveMarket = ActiveMarket
  { activeRefCount :: !Int
  , activeCommands :: !(TQueue RunnerCommand)
  , activeThread :: !ThreadId
  , activeDone :: !(MVar ())
  , activeStopTimer :: !(Maybe ThreadId)
  }

data MarketSupervisor = MarketSupervisor
  { supervisorMarkets :: !(MVar (Map.Map MarketId ActiveMarket))
  , supervisorSettings :: !SupervisorSettings
  , supervisorService :: !MarketSimulationService
  , supervisorBroadcast :: !MarketBroadcast
  }

data RunnerState = RunnerState
  { runnerRunning :: !Bool
  , runnerMarket :: !MarketState
  , runnerDeadlineNs :: !Word64
  , runnerSpentMs :: !Double
  , runnerTickCount :: !Int
  }

data RunnerEvent
  = RunnerCommandReceived !RunnerCommand
  | RunnerTickDue

data RunnerExit
  = RunnerStopped
  | RunnerUnavailable

data TickResult
  = TickContinued !RunnerState
  | TickMarketRemoved

withMarketSupervisor
  :: SupervisorSettings
  -> MarketSimulationService
  -> MarketBroadcast
  -> (MarketSupervisor -> IO a)
  -> IO a
withMarketSupervisor settings service broadcast useSupervisor = do
  markets <- newMVar Map.empty
  let supervisor =
        MarketSupervisor
          { supervisorMarkets = markets
          , supervisorSettings = settings
          , supervisorService = service
          , supervisorBroadcast = broadcast
          }
  useSupervisor supervisor `finally` shutdown supervisor

shutdown :: MarketSupervisor -> IO ()
shutdown supervisor = do
  markets <- swapMVar (supervisorMarkets supervisor) Map.empty
  for_ markets $ \active -> do
    traverse_ killThread (activeStopTimer active)
    killThread (activeThread active)

withActiveMarket :: MarketSupervisor -> MarketId -> IO a -> IO a
withActiveMarket supervisor marketId =
  bracket_ (acquireMarket supervisor marketId) (releaseMarket supervisor marketId)

acquireMarket :: MarketSupervisor -> MarketId -> IO ()
acquireMarket supervisor marketId =
  modifyMVar_ (supervisorMarkets supervisor) $ \markets ->
    case Map.lookup marketId markets of
      Just active -> do
        traverse_ killThread (activeStopTimer active)
        finished <- runnerFinished active
        replacement <- case finished of
          True -> startRunner supervisor marketId
          False -> pure active
        pure
          ( Map.insert
              marketId
              replacement {activeRefCount = activeRefCount active + 1, activeStopTimer = Nothing}
              markets
          )
      Nothing -> do
        active <- startRunner supervisor marketId
        pure (Map.insert marketId active {activeRefCount = 1} markets)

runnerFinished :: ActiveMarket -> IO Bool
runnerFinished = fmap not . isEmptyMVar . activeDone

activeMarketCount :: MarketSupervisor -> IO Int
activeMarketCount supervisor =
  withMVar (supervisorMarkets supervisor) $ \markets ->
    length . filter not <$> traverse runnerFinished (Map.elems markets)

releaseMarket :: MarketSupervisor -> MarketId -> IO ()
releaseMarket supervisor marketId =
  modifyMVar_ (supervisorMarkets supervisor) $ \markets ->
    case Map.lookup marketId markets of
      Nothing -> pure markets
      Just active
        | activeRefCount active > 1 ->
            pure (Map.insert marketId active {activeRefCount = activeRefCount active - 1} markets)
        | otherwise -> do
            timer <- forkIO (idleThenStop supervisor marketId)
            pure
              (Map.insert marketId active {activeRefCount = 0, activeStopTimer = Just timer} markets)

idleThenStop :: MarketSupervisor -> MarketId -> IO ()
idleThenStop supervisor marketId = do
  threadDelay (settingsIdleGraceMicros (supervisorSettings supervisor))
  modifyMVar_ (supervisorMarkets supervisor) $ \markets ->
    case Map.lookup marketId markets of
      Just active | activeRefCount active == 0 -> do
        atomically (writeTQueue (activeCommands active) RunnerStop)
        readMVar (activeDone active)
        pure (Map.delete marketId markets)
      _ -> pure markets

runtimePortFor :: MarketSupervisor -> MarketRuntimePort
runtimePortFor supervisor =
  MarketRuntimePort
    { runtimeSetRunning = \marketId running ->
        withMVar (supervisorMarkets supervisor) $ \markets -> do
          live <-
            traverse (\active -> (,) active <$> runnerFinished active) (Map.lookup marketId markets)
          case live of
            Just (active, False) ->
              atomically (writeTQueue (activeCommands active) (RunnerSetRunning running))
            _ -> changeRunning (supervisorService supervisor) marketId running
    }

startRunner :: MarketSupervisor -> MarketId -> IO ActiveMarket
startRunner supervisor marketId = do
  let broadcast = supervisorBroadcast supervisor
  commands <- newTQueueIO
  done <- newEmptyMVar
  prepareMarket broadcast marketId
  thread <-
    forkIO $
      ( (runMarket supervisor marketId commands >>= settleRunner broadcast marketId)
          `onException` forgetMarket broadcast marketId
      )
        `finally` putMVar done ()
  pure
    ActiveMarket
      { activeRefCount = 0
      , activeCommands = commands
      , activeThread = thread
      , activeDone = done
      , activeStopTimer = Nothing
      }

settleRunner :: MarketBroadcast -> MarketId -> RunnerExit -> IO ()
settleRunner broadcast marketId RunnerStopped = forgetMarket broadcast marketId
settleRunner broadcast marketId RunnerUnavailable = closeMarket broadcast marketId

runMarket :: MarketSupervisor -> MarketId -> TQueue RunnerCommand -> IO RunnerExit
runMarket supervisor marketId commands = do
  booted <- trySync (bootMarket (supervisorService supervisor) marketId)
  case booted of
    Left err -> do
      logLine ("market " <> show marketId <> " failed to boot: " <> show err)
      pure RunnerUnavailable
    Right Nothing -> do
      logLine ("market " <> show marketId <> " not found")
      pure RunnerUnavailable
    Right (Just market) -> do
      now <- getMonotonicTimeNSec
      runnerLoop
        supervisor
        marketId
        commands
        RunnerState
          { runnerRunning = bootedRunning market
          , runnerMarket = bootedState market
          , runnerDeadlineNs = now + tickIntervalNs
          , runnerSpentMs = 0.0
          , runnerTickCount = 0
          }

runnerLoop
  :: MarketSupervisor -> MarketId -> TQueue RunnerCommand -> RunnerState -> IO RunnerExit
runnerLoop supervisor marketId commands st = do
  event <- waitRunnerEvent (settingsAutorun (supervisorSettings supervisor)) commands st
  case event of
    RunnerCommandReceived RunnerStop -> pure RunnerStopped
    RunnerCommandReceived (RunnerSetRunning running) -> do
      outcome <- trySync (changeRunning (supervisorService supervisor) marketId running)
      case outcome of
        Left err -> do
          logLine ("market " <> show marketId <> " failed to change running: " <> show err)
          runnerLoop supervisor marketId commands st
        Right () -> do
          now <- getMonotonicTimeNSec
          runnerLoop supervisor marketId commands (applyRunning now running st)
    RunnerTickDue -> do
      result <- runTick supervisor marketId st
      case result of
        TickContinued next -> runnerLoop supervisor marketId commands next
        TickMarketRemoved -> do
          logLine ("market " <> show marketId <> " was removed; stopping its simulation")
          pure RunnerUnavailable

applyRunning :: Word64 -> Bool -> RunnerState -> RunnerState
applyRunning now running st
  | running && not (runnerRunning st) =
      st {runnerRunning = True, runnerDeadlineNs = now + tickIntervalNs}
  | otherwise = st {runnerRunning = running}

runTick :: MarketSupervisor -> MarketId -> RunnerState -> IO TickResult
runTick supervisor marketId st = do
  startNs <- getMonotonicTimeNSec
  outcome <-
    trySync
      (advanceMarket (supervisorService supervisor) marketId (runnerMarket st) >>= evaluate)
  endNs <- getMonotonicTimeNSec
  let deadline = nextDeadline (runnerDeadlineNs st) endNs
  case outcome of
    Left err -> do
      logLine ("market " <> show marketId <> " tick failed: " <> show err)
      pure (TickContinued st {runnerDeadlineNs = deadline})
    Right MarketRemoved -> pure TickMarketRemoved
    Right (Advanced market1) -> do
      let spent = runnerSpentMs st + elapsedMillis startNs endNs
          count = runnerTickCount st + 1
          isPulse = marketTicks market1 `mod` ticksPerSecond == 0
          advanced = st {runnerMarket = market1, runnerDeadlineNs = deadline}
      case isPulse of
        True -> do
          publishTickCost (supervisorBroadcast supervisor) marketId (spent / fromIntegral count)
          pure (TickContinued advanced {runnerSpentMs = 0.0, runnerTickCount = 0})
        False -> pure (TickContinued advanced {runnerSpentMs = spent, runnerTickCount = count})

waitRunnerEvent :: Bool -> TQueue RunnerCommand -> RunnerState -> IO RunnerEvent
waitRunnerEvent autorun commands st
  | autorun && runnerRunning st = do
      now <- getMonotonicTimeNSec
      delay <- registerDelay (microsUntil now (runnerDeadlineNs st))
      atomically $
        (RunnerCommandReceived <$> readTQueue commands)
          <|> (readTVar delay >>= check >> pure RunnerTickDue)
  | otherwise = RunnerCommandReceived <$> atomically (readTQueue commands)

tickIntervalNs :: Word64
tickIntervalNs = fromIntegral tickMs * 1000000

nextDeadline :: Word64 -> Word64 -> Word64
nextDeadline previous now
  | scheduled > now = scheduled
  | otherwise = now + tickIntervalNs
  where
    scheduled = previous + tickIntervalNs

microsUntil :: Word64 -> Word64 -> Int
microsUntil now deadline
  | deadline > now = fromIntegral ((deadline - now) `div` 1000)
  | otherwise = 0

elapsedMillis :: Word64 -> Word64 -> Double
elapsedMillis startNs endNs
  | endNs >= startNs = fromIntegral (endNs - startNs) / 1000000.0
  | otherwise = 0.0

logLine :: String -> IO ()
logLine = hPutStrLn stderr
