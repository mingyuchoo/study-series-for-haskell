{-# LANGUAGE LambdaCase      #-}
{-# LANGUAGE RecordWildCards #-}

module Saju.Context.ProfileDiagnosis
  ( DiagnosisCommand (..)
  , DiagnosisContext (..)
  , DiagnosisError (..)
  , DiagnosisEvent (..)
  , DiagnosisStage (..)
  , DiagnosisState (..)
  , diagnosisMachine
  , diagnosisStageOf
  , mkDiagnosisContext
  , runProfileDiagnosis
  , standardDiagnosisCommands
  , transitionDiagnosis
  ) where

import Saju.DCI.Roles (ProfileAuditor (..), RiskAssessor (..), StrengthAssessor (..))
import Saju.Domain.Core (Person)
import Saju.Domain.Diagnosis (DiagnosisReport (..), Risk, Strength, classifyBalance)
import Saju.StateMachine.Core
  ( ExecutionFailure
  , ExecutionTrace
  , StateMachine (..)
  , TransitionResult (..)
  , runCommands
  )

newtype DiagnosisContext = DiagnosisContext { auditorRole :: ProfileAuditor }
  deriving (Show, Eq)

mkDiagnosisContext :: Person -> DiagnosisContext
mkDiagnosisContext person =
  DiagnosisContext
    { auditorRole = ProfileAuditor person
    }

data DiagnosisStage = StageDiagnosisPending | StageStrengthsEvaluated | StageDiagnosisCompleted
  deriving (Show, Eq, Ord, Enum, Bounded)

data DiagnosisState = DiagnosisPending
                    | StrengthsEvaluated [Strength]
                    | DiagnosisCompleted DiagnosisReport
  deriving (Show, Eq)

data DiagnosisCommand = EvaluateStrengths | EvaluateRisks
  deriving (Show, Eq, Ord, Enum, Bounded)

data DiagnosisEvent = StrengthsAssessed [Strength]
                    | RisksAssessed [Risk]
                    | ProfileDiagnosed DiagnosisReport
  deriving (Show, Eq)

data DiagnosisError = InvalidDiagnosisTransition
  { diagErrStage   :: DiagnosisStage
  , diagErrCommand :: DiagnosisCommand
  }
  deriving (Show, Eq)

diagnosisStageOf :: DiagnosisState -> DiagnosisStage
diagnosisStageOf DiagnosisPending       = StageDiagnosisPending
diagnosisStageOf (StrengthsEvaluated _) = StageStrengthsEvaluated
diagnosisStageOf (DiagnosisCompleted _) = StageDiagnosisCompleted

transitionDiagnosis
  :: DiagnosisContext
  -> DiagnosisState
  -> DiagnosisCommand
  -> TransitionResult DiagnosisState DiagnosisEvent DiagnosisError
transitionDiagnosis DiagnosisContext {..} state cmd =
  case (state, cmd) of
    (DiagnosisPending, EvaluateStrengths) ->
      let foundStrengths = assessStrengths auditorRole
       in Transitioned
            (StrengthsEvaluated foundStrengths)
            [StrengthsAssessed foundStrengths]
    (StrengthsEvaluated foundStrengths, EvaluateRisks) ->
      let foundRisks = assessRisks auditorRole
          report =
            DiagnosisReport
              { diagnosedStrengths = foundStrengths
              , diagnosedRisks = foundRisks
              , balanceStatus = classifyBalance foundRisks
              }
       in Transitioned
            (DiagnosisCompleted report)
            [RisksAssessed foundRisks, ProfileDiagnosed report]
    _ ->
      TransitionRejected
        state
        InvalidDiagnosisTransition
          { diagErrStage = diagnosisStageOf state
          , diagErrCommand = cmd
          }

diagnosisMachine
  :: StateMachine
       DiagnosisContext
       DiagnosisState
       DiagnosisCommand
       DiagnosisEvent
       DiagnosisError
diagnosisMachine =
  StateMachine
    { machineStep = transitionDiagnosis
    , isTerminal = \case
        DiagnosisCompleted _ -> True
        _ -> False
    }

standardDiagnosisCommands :: [DiagnosisCommand]
standardDiagnosisCommands =
  [ EvaluateStrengths
  , EvaluateRisks
  ]

runProfileDiagnosis
  :: Person
  -> Either
       (ExecutionFailure DiagnosisState DiagnosisCommand DiagnosisError)
       (ExecutionTrace DiagnosisState DiagnosisEvent)
runProfileDiagnosis person =
  runCommands
    diagnosisMachine
    (mkDiagnosisContext person)
    DiagnosisPending
    standardDiagnosisCommands
