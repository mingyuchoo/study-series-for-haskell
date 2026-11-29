module Saju.StateMachine.Core
  ( ExecutionFailure (..)
  , ExecutionTrace (..)
  , StateMachine (..)
  , TransitionResult (..)
  , runCommands
  , runUntilTerminal
  , step
  ) where

data TransitionResult s evt err = Transitioned s [evt]
                                | TransitionRejected s err
  deriving (Show, Eq)

data ExecutionTrace s evt = ExecutionTrace
  { finalState   :: s
  , stateHistory :: [s]
  , eventLog     :: [evt]
  }
  deriving (Show, Eq)

data ExecutionFailure s cmd err = ExecutionFailure
  { failedAtStep  :: Int
  , failedState   :: s
  , failedCommand :: cmd
  , failureReason :: err
  }
  deriving (Show, Eq)

data StateMachine ctx s cmd evt err = StateMachine
  { machineStep :: ctx -> s -> cmd -> TransitionResult s evt err
  , isTerminal  :: s -> Bool
  }

step
  :: StateMachine ctx s cmd evt err
  -> ctx
  -> s
  -> cmd
  -> TransitionResult s evt err
step = machineStep

runCommands
  :: StateMachine ctx s cmd evt err
  -> ctx
  -> s
  -> [cmd]
  -> Either (ExecutionFailure s cmd err) (ExecutionTrace s evt)
runCommands sm ctx initial = go 1 initial [initial] []
  where
    go _ current revStates revEvents [] =
      Right
        ExecutionTrace
          { finalState = current
          , stateHistory = reverse revStates
          , eventLog = reverse revEvents
          }
    go idx current revStates revEvents (cmd : rest) =
      case machineStep sm ctx current cmd of
        Transitioned next evts ->
          go (idx + 1) next (next : revStates) (reverse evts ++ revEvents) rest
        TransitionRejected stuck err ->
          Left
            ExecutionFailure
              { failedAtStep = idx
              , failedState = stuck
              , failedCommand = cmd
              , failureReason = err
              }

runUntilTerminal
  :: Int
  -> (s -> Maybe cmd)
  -> StateMachine ctx s cmd evt err
  -> ctx
  -> s
  -> Either (ExecutionFailure s cmd err) (ExecutionTrace s evt)
runUntilTerminal maxSteps nextCmd sm ctx initial =
  go 1 maxSteps initial [initial] []
  where
    go idx remaining current revStates revEvents
      | isTerminal sm current || remaining <= 0 =
          Right
            ExecutionTrace
              { finalState = current
              , stateHistory = reverse revStates
              , eventLog = reverse revEvents
              }
      | otherwise =
          case nextCmd current of
            Nothing ->
              Right
                ExecutionTrace
                  { finalState = current
                  , stateHistory = reverse revStates
                  , eventLog = reverse revEvents
                  }
            Just cmd ->
              case machineStep sm ctx current cmd of
                Transitioned next evts ->
                  go
                    (idx + 1)
                    (remaining - 1)
                    next
                    (next : revStates)
                    (reverse evts ++ revEvents)
                TransitionRejected stuck err ->
                  Left
                    ExecutionFailure
                      { failedAtStep = idx
                      , failedState = stuck
                      , failedCommand = cmd
                      , failureReason = err
                      }
