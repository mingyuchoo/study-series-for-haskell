module Application.Market.Runner
  ( Runner (..)
  , RunnerEffect (..)
  , RunnerEvent (..)
  , Schedule (..)
  , TickCost (..)
  , bootRunner
  , microsUntil
  , runnerActivity
  , runnerDeadline
  , stepRunner
  , tickIntervalNs
  ) where

import Data.Word (Word64)

import Domain.Market.Simulation (MarketState (..))
import Domain.Market.Types (MarketActivity (..), tickMs, ticksPerSecond)

data Schedule
  = Idle
  | DueAt !Word64
  deriving stock (Eq, Show)

data TickCost = TickCost
  { costSpentMs :: !Double
  , costTicks :: !Int
  }
  deriving stock (Eq, Show)

data Runner = Runner
  { runnerMarket :: !MarketState
  , runnerSchedule :: !Schedule
  , runnerCost :: !TickCost
  }
  deriving stock (Show)

data RunnerEvent
  = ActivityApplied !Word64 !MarketActivity
  | TickCompleted !Word64 !Word64 !MarketState
  | TickFailed !Word64
  deriving stock (Show)

newtype RunnerEffect
  = ReportTickCost Double
  deriving stock (Eq, Show)

tickIntervalNs :: Word64
tickIntervalNs = fromIntegral tickMs * 1000000

noCost :: TickCost
noCost = TickCost {costSpentMs = 0.0, costTicks = 0}

bootRunner :: Word64 -> MarketActivity -> MarketState -> Runner
bootRunner now activity market =
  Runner
    { runnerMarket = market
    , runnerSchedule = scheduleFor now activity Idle
    , runnerCost = noCost
    }

runnerActivity :: Runner -> MarketActivity
runnerActivity runner =
  case runnerSchedule runner of
    Idle -> Paused
    DueAt _ -> Running

runnerDeadline :: Runner -> Maybe Word64
runnerDeadline runner =
  case runnerSchedule runner of
    Idle -> Nothing
    DueAt deadline -> Just deadline

stepRunner :: Runner -> RunnerEvent -> (Runner, [RunnerEffect])
stepRunner runner event =
  case event of
    ActivityApplied now activity ->
      (runner {runnerSchedule = scheduleFor now activity (runnerSchedule runner)}, [])
    TickFailed finishedNs ->
      (runner {runnerSchedule = reschedule finishedNs (runnerSchedule runner)}, [])
    TickCompleted startedNs finishedNs market ->
      settleCost
        market
        (accumulate startedNs finishedNs (runnerCost runner))
        runner
          { runnerMarket = market
          , runnerSchedule = reschedule finishedNs (runnerSchedule runner)
          }

scheduleFor :: Word64 -> MarketActivity -> Schedule -> Schedule
scheduleFor now Running Idle = DueAt (now + tickIntervalNs)
scheduleFor _ Running scheduled = scheduled
scheduleFor _ Paused _ = Idle

reschedule :: Word64 -> Schedule -> Schedule
reschedule _ Idle = Idle
reschedule now (DueAt previous)
  | next > now = DueAt next
  | otherwise = DueAt (now + tickIntervalNs)
  where
    next = previous + tickIntervalNs

accumulate :: Word64 -> Word64 -> TickCost -> TickCost
accumulate startedNs finishedNs cost =
  TickCost
    { costSpentMs = costSpentMs cost + elapsedMillis startedNs finishedNs
    , costTicks = costTicks cost + 1
    }

settleCost :: MarketState -> TickCost -> Runner -> (Runner, [RunnerEffect])
settleCost market cost runner
  | isPulse = (runner {runnerCost = noCost}, [ReportTickCost averageMs])
  | otherwise = (runner {runnerCost = cost}, [])
  where
    isPulse = marketTicks market `mod` ticksPerSecond == 0
    averageMs = costSpentMs cost / fromIntegral (max 1 (costTicks cost))

elapsedMillis :: Word64 -> Word64 -> Double
elapsedMillis startedNs finishedNs
  | finishedNs >= startedNs = fromIntegral (finishedNs - startedNs) / 1000000.0
  | otherwise = 0.0

microsUntil :: Word64 -> Word64 -> Int
microsUntil now deadline
  | deadline > now = fromIntegral ((deadline - now) `div` 1000)
  | otherwise = 0
