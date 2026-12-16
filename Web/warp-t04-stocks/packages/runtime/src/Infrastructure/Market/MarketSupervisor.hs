module Infrastructure.Market.MarketSupervisor
  ( MarketSupervisor
  , SupervisorSettings (..)
  , activeMarketCount
  , marketRuntimeFor
  , withActiveMarket
  , withMarketSupervisor
  ) where

import Application.Market.Roles (MarketRuntime (..))
import Application.Market.Runner
  ( Runner (..)
  , RunnerEffect (..)
  , RunnerEvent (..)
  , bootRunnerWithInterval
  , microsUntil
  , runnerDeadline
  , stepRunner
  , tickIntervalNsFor
  )
import Application.Market.Simulation
  ( AdvanceOutcome (..)
  , BootedMarket (..)
  , MarketSimulationService (..)
  )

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

import Domain.Market.Types (MarketActivity, MarketId)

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
  , settingsTickIntervalMs :: !Int
  , settingsBatchTicks :: !Int
  }

data RunnerCommand
  = RunnerSetActivity !MarketActivity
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

data RunnerWake
  = CommandArrived !RunnerCommand
  | TickDue

data RunnerExit
  = RunnerStopped
  | RunnerUnavailable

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

marketRuntimeFor :: MarketSupervisor -> MarketRuntime
marketRuntimeFor supervisor =
  MarketRuntime
    { requestActivity = \marketId activity ->
        withMVar (supervisorMarkets supervisor) $ \markets -> do
          live <-
            traverse (\active -> (,) active <$> runnerFinished active) (Map.lookup marketId markets)
          case live of
            Just (active, False) ->
              atomically (writeTQueue (activeCommands active) (RunnerSetActivity activity))
            _ -> changeActivity (supervisorService supervisor) marketId activity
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
      let intervalNs = tickIntervalNsFor (settingsTickIntervalMs (supervisorSettings supervisor))
      runnerLoop
        supervisor
        marketId
        commands
        (bootRunnerWithInterval intervalNs now (bootedActivity market) (bootedState market))

runnerLoop
  :: MarketSupervisor -> MarketId -> TQueue RunnerCommand -> Runner -> IO RunnerExit
runnerLoop supervisor marketId commands runner = do
  wake <- awaitWake (settingsAutorun (supervisorSettings supervisor)) commands runner
  case wake of
    CommandArrived RunnerStop -> pure RunnerStopped
    CommandArrived (RunnerSetActivity activity) -> do
      outcome <- trySync (changeActivity service marketId activity)
      case outcome of
        Left err -> do
          logLine ("market " <> show marketId <> " failed to change activity: " <> show err)
          runnerLoop supervisor marketId commands runner
        Right () -> do
          now <- getMonotonicTimeNSec
          continueWith (ActivityApplied now activity)
    TickDue -> do
      startedNs <- getMonotonicTimeNSec
      let batchTicks = settingsBatchTicks (supervisorSettings supervisor)
      outcome <-
        trySync
          (advanceMarketBatch service batchTicks marketId (runnerMarket runner) >>= evaluate)
      finishedNs <- getMonotonicTimeNSec
      case outcome of
        Left err -> do
          logLine ("market " <> show marketId <> " tick failed: " <> show err)
          continueWith (TickFailed finishedNs)
        Right MarketRemoved -> do
          logLine ("market " <> show marketId <> " was removed; stopping its simulation")
          pure RunnerUnavailable
        Right (Advanced market) -> continueWith (TickCompleted startedNs finishedNs market)
  where
    service = supervisorService supervisor
    continueWith event = do
      let (next, effects) = stepRunner runner event
      traverse_ (performEffect supervisor marketId) effects
      runnerLoop supervisor marketId commands next

performEffect :: MarketSupervisor -> MarketId -> RunnerEffect -> IO ()
performEffect supervisor marketId (ReportTickCost averageMs) =
  publishTickCost (supervisorBroadcast supervisor) marketId averageMs

awaitWake :: Bool -> TQueue RunnerCommand -> Runner -> IO RunnerWake
awaitWake autorun commands runner =
  case runnerDeadline runner of
    Just deadline | autorun -> do
      now <- getMonotonicTimeNSec
      delay <- registerDelay (microsUntil now deadline)
      atomically $
        (CommandArrived <$> readTQueue commands)
          <|> (readTVar delay >>= check >> pure TickDue)
    _ -> CommandArrived <$> atomically (readTQueue commands)

logLine :: String -> IO ()
logLine = hPutStrLn stderr
