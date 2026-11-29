{-# LANGUAGE LambdaCase      #-}
{-# LANGUAGE RecordWildCards #-}

module Saju.Context.WealthGrowth
  ( GrowthCommand (..)
  , GrowthError (..)
  , GrowthEvent (..)
  , GrowthProgress (..)
  , GrowthStage (..)
  , GrowthState (..)
  , WealthGrowthContext (..)
  , growthCommandsForCycles
  , growthStageOf
  , mkWealthGrowthContext
  , runWealthGrowth
  , transitionGrowth
  , wealthGrowthMachine
  ) where

import Saju.DCI.Roles (CompoundingEngine (..), WealthCompounder (..))
import Saju.Domain.WealthSystem
  ( CycleSnapshot (..)
  , GrowthPolicy
  , GrowthSummary (..)
  , WealthSystem
  )
import Saju.StateMachine.Core
  ( ExecutionFailure (..)
  , ExecutionTrace
  , StateMachine (..)
  , TransitionResult (..)
  , runCommands
  )

newtype WealthGrowthContext = WealthGrowthContext { compounderRole :: CompoundingEngine }
  deriving (Show, Eq)

mkWealthGrowthContext :: GrowthPolicy -> WealthGrowthContext
mkWealthGrowthContext policy =
  WealthGrowthContext
    { compounderRole = CompoundingEngine policy
    }

data GrowthProgress = GrowthProgress
  { gpInitialSystem :: WealthSystem
  , gpCurrentCycle  :: Int
  , gpCurrentSystem :: WealthSystem
  , gpSnapshots     :: [CycleSnapshot]
  }
  deriving (Show, Eq)

data GrowthStage = StageGrowthInitialized | StageGrowthCompounding | StageGrowthCompleted
  deriving (Show, Eq, Ord, Enum, Bounded)

data GrowthState = GrowthInitialized WealthSystem
                 | GrowthCompounding GrowthProgress
                 | GrowthCompleted GrowthSummary
  deriving (Show, Eq)

data GrowthCommand = AdvanceCycle | FinalizeGrowth
  deriving (Show, Eq, Ord, Enum, Bounded)

data GrowthEvent = CycleCompounded CycleSnapshot
                 | GrowthFinalized GrowthSummary
  deriving (Show, Eq)

data GrowthError = InvalidGrowthTransition GrowthStage GrowthCommand
                 | InvalidCycleCount Int
  deriving (Show, Eq)

growthStageOf :: GrowthState -> GrowthStage
growthStageOf (GrowthInitialized _) = StageGrowthInitialized
growthStageOf (GrowthCompounding _) = StageGrowthCompounding
growthStageOf (GrowthCompleted _)   = StageGrowthCompleted

transitionGrowth
  :: WealthGrowthContext
  -> GrowthState
  -> GrowthCommand
  -> TransitionResult GrowthState GrowthEvent GrowthError
transitionGrowth WealthGrowthContext {..} state cmd =
  case (state, cmd) of
    (GrowthInitialized initialSys, AdvanceCycle) ->
      let nextSys = compoundCycle compounderRole initialSys
          snap = CycleSnapshot {snapshotCycle = 1, snapshotSystem = nextSys}
          progress =
            GrowthProgress
              { gpInitialSystem = initialSys
              , gpCurrentCycle = 1
              , gpCurrentSystem = nextSys
              , gpSnapshots = [snap]
              }
       in Transitioned (GrowthCompounding progress) [CycleCompounded snap]
    (GrowthCompounding GrowthProgress {..}, AdvanceCycle) ->
      let nextCycle = gpCurrentCycle + 1
          nextSys = compoundCycle compounderRole gpCurrentSystem
          snap = CycleSnapshot {snapshotCycle = nextCycle, snapshotSystem = nextSys}
          progress =
            GrowthProgress
              { gpInitialSystem = gpInitialSystem
              , gpCurrentCycle = nextCycle
              , gpCurrentSystem = nextSys
              , gpSnapshots = gpSnapshots ++ [snap]
              }
       in Transitioned (GrowthCompounding progress) [CycleCompounded snap]
    (GrowthInitialized initialSys, FinalizeGrowth) ->
      let summary =
            GrowthSummary
              { totalCycles = 0
              , initialSystem = initialSys
              , finalSystem = initialSys
              , cycleSnapshots = []
              }
       in Transitioned (GrowthCompleted summary) [GrowthFinalized summary]
    (GrowthCompounding GrowthProgress {..}, FinalizeGrowth) ->
      let summary =
            GrowthSummary
              { totalCycles = gpCurrentCycle
              , initialSystem = gpInitialSystem
              , finalSystem = gpCurrentSystem
              , cycleSnapshots = gpSnapshots
              }
       in Transitioned (GrowthCompleted summary) [GrowthFinalized summary]
    (GrowthCompleted _, _) ->
      TransitionRejected state (InvalidGrowthTransition StageGrowthCompleted cmd)

wealthGrowthMachine
  :: StateMachine
       WealthGrowthContext
       GrowthState
       GrowthCommand
       GrowthEvent
       GrowthError
wealthGrowthMachine =
  StateMachine
    { machineStep = transitionGrowth
    , isTerminal = \case
        GrowthCompleted _ -> True
        _ -> False
    }

growthCommandsForCycles :: Int -> Either GrowthError [GrowthCommand]
growthCommandsForCycles n
  | n < 0 = Left (InvalidCycleCount n)
  | otherwise = Right (replicate n AdvanceCycle ++ [FinalizeGrowth])

runWealthGrowth
  :: GrowthPolicy
  -> WealthSystem
  -> Int
  -> Either
       (ExecutionFailure GrowthState GrowthCommand GrowthError)
       (ExecutionTrace GrowthState GrowthEvent)
runWealthGrowth policy initialSys cycles =
  case growthCommandsForCycles cycles of
    Left err ->
      Left
        ExecutionFailure
          { failedAtStep = 0
          , failedState = GrowthInitialized initialSys
          , failedCommand = FinalizeGrowth
          , failureReason = err
          }
    Right cmds ->
      runCommands
        wealthGrowthMachine
        (mkWealthGrowthContext policy)
        (GrowthInitialized initialSys)
        cmds
