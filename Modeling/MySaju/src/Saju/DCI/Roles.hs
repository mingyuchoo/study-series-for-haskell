{-# LANGUAGE RecordWildCards #-}

module Saju.DCI.Roles
  (
    InformationInterpreter (..)
  , DecisionMaker (..)
  , ValueProducer (..)
  , AssetMonetizer (..)
  , SystemGovernor (..)
  , InputActor (..)
  , SelfActor (..)
  , OutputActor (..)
  , ValueActor (..)
  , ControlActor (..)

  , StrengthAssessor (..)
  , RiskAssessor (..)
  , ProfileAuditor (..)

  , RiskStrategist (..)
  , OpportunityStrategist (..)
  , InvestmentArbiter (..)
  , RiskSentinel (..)
  , OpportunityScout (..)
  , RuleArbiter (..)

  , WealthCompounder (..)
  , CompoundingEngine (..)
  )
where

import Saju.Domain.Core (Person (..), averageStrength)
import Saju.Domain.Decision
  ( InvestmentRule (..)
  , Opportunity (..)
  , RejectionReason (..)
  , Strategy (..)
  )
import Saju.Domain.Diagnosis (Risk (..), Strength (..))
import Saju.Domain.ValueFlow
  ( Asset (..)
  , Decision (..)
  , Governance (..)
  , Information (..)
  , Mind (..)
  , Product (..)
  )
import Saju.Domain.WealthSystem (GrowthPolicy (..), WealthSystem (..))


class InformationInterpreter actor where
  interpretInformation :: actor -> Information -> Mind

class DecisionMaker actor where
  makeDecision :: actor -> Mind -> Decision

class ValueProducer actor where
  produceValue :: actor -> Decision -> Product

class AssetMonetizer actor where
  monetizeProduct :: actor -> Product -> Asset

class SystemGovernor actor where
  governAsset :: actor -> Asset -> Governance

newtype InputActor = InputActor
  { unInputActor :: Person
  }
  deriving (Show, Eq)

newtype SelfActor = SelfActor
  { unSelfActor :: Person
  }
  deriving (Show, Eq)

newtype OutputActor = OutputActor
  { unOutputActor :: Person
  }
  deriving (Show, Eq)

newtype ValueActor = ValueActor
  { unValueActor :: Person
  }
  deriving (Show, Eq)

newtype ControlActor = ControlActor
  { unControlActor :: Person
  }
  deriving (Show, Eq)

instance InformationInterpreter InputActor where
  interpretInformation _ Information {..} =
    Mind
      { understanding = knowledge * 0.8 + insight * 0.2
      , judgment = knowledge * 0.4 + insight * 0.6
      }

instance DecisionMaker SelfActor where
  makeDecision (SelfActor Person {..}) Mind {..} =
    Decision
      { confidence = selfStrength * understanding
      , quality = judgment * inputStrength * selfStrength
      }

instance ValueProducer OutputActor where
  produceValue (OutputActor Person {..}) Decision {..} =
    Product
      { productivity = outputStrength * confidence
      , usefulness = outputStrength * quality
      }

instance AssetMonetizer ValueActor where
  monetizeProduct (ValueActor Person {..}) Product {..} =
    Asset
      { cashFlow = productivity * valueStrength
      , ownership = usefulness * valueStrength
      }

instance SystemGovernor ControlActor where
  governAsset (ControlActor Person {..}) Asset {..} =
    MkGovernance
      { controlCapacity = ownership * controlStrength
      , responsibility = cashFlow * controlStrength
      , stability = min controlStrength selfStrength
      }


class StrengthAssessor actor where
  assessStrengths :: actor -> [Strength]

class RiskAssessor actor where
  assessRisks :: actor -> [Risk]

newtype ProfileAuditor = ProfileAuditor
  { unProfileAuditor :: Person
  }
  deriving (Show, Eq)

instance StrengthAssessor ProfileAuditor where
  assessStrengths (ProfileAuditor person@Person {..}) =
    concat
      [ [InformationInterpretation | inputStrength >= 0.65]
      , [Execution | outputStrength >= 0.65]
      , [Monetization | valueStrength >= 0.75]
      , [Governance | controlStrength >= 0.70]
      , [SystemThinking | averageStrength person >= 0.65]
      ]

instance RiskAssessor ProfileAuditor where
  assessRisks (ProfileAuditor Person {..}) =
    concat
      [ [OverExpansion | valueStrength > selfStrength + 0.2]
      , [ResourceOverload | valueStrength + controlStrength > selfStrength * 2.5]
      , [ControlPressure | controlStrength > selfStrength + 0.15]
      ]


class RiskStrategist actor where
  evaluateRiskStrategy :: actor -> Strategy

class OpportunityStrategist actor where
  evaluateOpportunityStrategy :: actor -> Strategy

class InvestmentArbiter actor where
  arbitrateOpportunity :: actor -> Opportunity -> Either [RejectionReason] Opportunity

newtype RiskSentinel = RiskSentinel
  { unRiskSentinel :: Mind
  }
  deriving (Show, Eq)

newtype OpportunityScout = OpportunityScout
  { unOpportunityScout :: Product
  }
  deriving (Show, Eq)

newtype RuleArbiter = RuleArbiter
  { unRuleArbiter :: InvestmentRule
  }
  deriving (Show, Eq)

instance RiskStrategist RiskSentinel where
  evaluateRiskStrategy (RiskSentinel Mind {..})
    | judgment > 70 = Defensive
    | otherwise = Aggressive

instance OpportunityStrategist OpportunityScout where
  evaluateOpportunityStrategy (OpportunityScout Product {..})
    | productivity > 70 = Aggressive
    | otherwise = Defensive

instance InvestmentArbiter RuleArbiter where
  arbitrateOpportunity (RuleArbiter InvestmentRule {..}) opp@Opportunity {..} =
    case violations of
      [] -> Right opp
      rs -> Left rs
    where
      violations =
        [ExceedsMaxPositionSize positionSize maxPositionSize | positionSize > maxPositionSize]
          ++ [ExceedsRiskTolerance downsideRisk minMarginSafety | downsideRisk > minMarginSafety]


class WealthCompounder actor where
  compoundCycle :: actor -> WealthSystem -> WealthSystem

newtype CompoundingEngine = CompoundingEngine
  { unCompoundingEngine :: GrowthPolicy
  }
  deriving (Show, Eq)

instance WealthCompounder CompoundingEngine where
  compoundCycle (CompoundingEngine GrowthPolicy {..}) ws =
    ws
      { information = information ws * informationGrowthFactor
      , capability = capability ws + information ws * infoToCapabilityRate
      , production = production ws + capability ws * capabilityToProductionRate
      , assets = assets ws + production ws * productionToAssetsRate
      , governance = governance ws + assets ws * assetsToGovernanceRate
      }
