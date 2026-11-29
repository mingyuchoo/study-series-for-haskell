{-# LANGUAGE LambdaCase      #-}
{-# LANGUAGE RecordWildCards #-}

module Saju.Context.InvestmentDecision
  ( DecisionCommand (..)
  , DecisionError (..)
  , DecisionEvent (..)
  , DecisionStage (..)
  , DecisionState (..)
  , InvestmentDecisionContext (..)
  , decisionStageOf
  , investmentDecisionMachine
  , mkInvestmentDecisionContext
  , runInvestmentDecision
  , standardDecisionCommands
  , transitionDecision
  ) where

import Saju.DCI.Roles
  ( InvestmentArbiter (..)
  , OpportunityScout (..)
  , OpportunityStrategist (..)
  , RiskSentinel (..)
  , RiskStrategist (..)
  , RuleArbiter (..)
  )
import Saju.Domain.Decision
  ( ApprovedDecision (..)
  , Conflict (..)
  , InvestmentRule
  , Opportunity
  , RejectedDecision (..)
  , Strategy
  , StrategySignals (..)
  , resolveStrategyConflict
  )
import Saju.Domain.ValueFlow (Mind, Product)
import Saju.StateMachine.Core
  ( ExecutionFailure
  , ExecutionTrace
  , StateMachine (..)
  , TransitionResult (..)
  , runCommands
  )

data InvestmentDecisionContext = InvestmentDecisionContext
  { riskStrategistRole        :: RiskSentinel
  , opportunityStrategistRole :: OpportunityScout
  , arbiterRole               :: RuleArbiter
  }
  deriving (Show, Eq)

mkInvestmentDecisionContext
  :: Mind
  -> Product
  -> InvestmentRule
  -> InvestmentDecisionContext
mkInvestmentDecisionContext mind prod rule =
  InvestmentDecisionContext
    { riskStrategistRole = RiskSentinel mind
    , opportunityStrategistRole = OpportunityScout prod
    , arbiterRole = RuleArbiter rule
    }

data DecisionStage = StageAwaitingSignals | StageSignalsCollected | StageConsensusReached | StageConflictDetected | StageOpportunityApproved | StageOpportunityRejected
  deriving (Show, Eq, Ord, Enum, Bounded)

data DecisionState = AwaitingStrategySignals
                   | SignalsCollected StrategySignals
                   | ConsensusReached Strategy
                   | ConflictDetected Strategy Strategy
                   | OpportunityApproved ApprovedDecision
                   | OpportunityRejected RejectedDecision
  deriving (Show, Eq)

data DecisionCommand = CollectSignals
                     | ResolveConflict
                     | EvaluateOpportunity Opportunity
  deriving (Show, Eq)

data DecisionEvent = SignalsEvaluated StrategySignals
                   | StrategyAgreed Strategy
                   | StrategyConflictDetected Strategy Strategy
                   | InvestmentApproved ApprovedDecision
                   | InvestmentRejected RejectedDecision
  deriving (Show, Eq)

data DecisionError = InvalidDecisionTransition
  { decErrStage   :: DecisionStage
  , decErrCommand :: DecisionCommand
  }
  deriving (Show, Eq)

decisionStageOf :: DecisionState -> DecisionStage
decisionStageOf AwaitingStrategySignals = StageAwaitingSignals
decisionStageOf (SignalsCollected _)    = StageSignalsCollected
decisionStageOf (ConsensusReached _)    = StageConsensusReached
decisionStageOf (ConflictDetected _ _)  = StageConflictDetected
decisionStageOf (OpportunityApproved _) = StageOpportunityApproved
decisionStageOf (OpportunityRejected _) = StageOpportunityRejected

applyRuleArbitration
  :: RuleArbiter
  -> Conflict Strategy
  -> Opportunity
  -> TransitionResult DecisionState DecisionEvent DecisionError
applyRuleArbitration arbiter resolution opp =
  case arbitrateOpportunity arbiter opp of
    Right approvedOpp ->
      let approved =
            ApprovedDecision
              { approvedConflictResolution = resolution
              , approvedOpportunity = approvedOpp
              }
       in Transitioned (OpportunityApproved approved) [InvestmentApproved approved]
    Left reasons ->
      let rejected =
            RejectedDecision
              { rejectedConflictResolution = resolution
              , rejectedOpportunity = opp
              , rejectionReasons = reasons
              }
       in Transitioned (OpportunityRejected rejected) [InvestmentRejected rejected]

transitionDecision
  :: InvestmentDecisionContext
  -> DecisionState
  -> DecisionCommand
  -> TransitionResult DecisionState DecisionEvent DecisionError
transitionDecision InvestmentDecisionContext {..} state cmd =
  case (state, cmd) of
    (AwaitingStrategySignals, CollectSignals) ->
      let signals =
            StrategySignals
              { riskViewStrategy = evaluateRiskStrategy riskStrategistRole
              , opportunityViewStrategy = evaluateOpportunityStrategy opportunityStrategistRole
              }
       in Transitioned (SignalsCollected signals) [SignalsEvaluated signals]
    (SignalsCollected StrategySignals {..}, ResolveConflict) ->
      case resolveStrategyConflict riskViewStrategy opportunityViewStrategy of
        Agreement agreed ->
          Transitioned (ConsensusReached agreed) [StrategyAgreed agreed]
        Conflict leftStrat rightStrat ->
          Transitioned
            (ConflictDetected leftStrat rightStrat)
            [StrategyConflictDetected leftStrat rightStrat]
    (ConsensusReached agreed, EvaluateOpportunity opp) ->
      applyRuleArbitration arbiterRole (Agreement agreed) opp
    (ConflictDetected leftStrat rightStrat, EvaluateOpportunity opp) ->
      applyRuleArbitration arbiterRole (Conflict leftStrat rightStrat) opp
    _ ->
      TransitionRejected
        state
        InvalidDecisionTransition
          { decErrStage = decisionStageOf state
          , decErrCommand = cmd
          }

investmentDecisionMachine
  :: StateMachine
       InvestmentDecisionContext
       DecisionState
       DecisionCommand
       DecisionEvent
       DecisionError
investmentDecisionMachine =
  StateMachine
    { machineStep = transitionDecision
    , isTerminal = \case
        OpportunityApproved _ -> True
        OpportunityRejected _ -> True
        _ -> False
    }

standardDecisionCommands :: Opportunity -> [DecisionCommand]
standardDecisionCommands opp =
  [ CollectSignals
  , ResolveConflict
  , EvaluateOpportunity opp
  ]

runInvestmentDecision
  :: Mind
  -> Product
  -> InvestmentRule
  -> Opportunity
  -> Either
       (ExecutionFailure DecisionState DecisionCommand DecisionError)
       (ExecutionTrace DecisionState DecisionEvent)
runInvestmentDecision mind prod rule opp =
  runCommands
    investmentDecisionMachine
    (mkInvestmentDecisionContext mind prod rule)
    AwaitingStrategySignals
    (standardDecisionCommands opp)
