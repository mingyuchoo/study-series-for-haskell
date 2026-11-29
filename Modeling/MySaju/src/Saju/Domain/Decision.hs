module Saju.Domain.Decision
  ( ApprovedDecision (..)
  , Conflict (..)
  , DecisionOutcome (..)
  , InvestmentRule (..)
  , Opportunity (..)
  , RejectedDecision (..)
  , RejectionReason (..)
  , Strategy (..)
  , StrategySignals (..)
  , defaultRules
  , resolveStrategyConflict
  ) where

data Strategy = Defensive | Aggressive
  deriving (Show, Eq, Ord)

data Conflict a = Agreement a
                | Conflict a a
  deriving (Show, Eq)

data StrategySignals = StrategySignals
  { riskViewStrategy        :: Strategy
  , opportunityViewStrategy :: Strategy
  }
  deriving (Show, Eq)

data InvestmentRule = InvestmentRule
  { maxPositionSize :: Double
  , maxLeverage     :: Double
  , minMarginSafety :: Double
  }
  deriving (Show, Eq)

data Opportunity = Opportunity
  { expectedReturn :: Double
  , downsideRisk   :: Double
  , positionSize   :: Double
  }
  deriving (Show, Eq)

data RejectionReason = ExceedsMaxPositionSize Double Double
                     | ExceedsRiskTolerance Double Double
  deriving (Show, Eq)

data ApprovedDecision = ApprovedDecision
  { approvedConflictResolution :: Conflict Strategy
  , approvedOpportunity        :: Opportunity
  }
  deriving (Show, Eq)

data RejectedDecision = RejectedDecision
  { rejectedConflictResolution :: Conflict Strategy
  , rejectedOpportunity        :: Opportunity
  , rejectionReasons           :: [RejectionReason]
  }
  deriving (Show, Eq)

data DecisionOutcome = DecisionApproved ApprovedDecision
                     | DecisionRejected RejectedDecision
  deriving (Show, Eq)

defaultRules :: InvestmentRule
defaultRules =
  InvestmentRule
    { maxPositionSize = 0.10
    , maxLeverage = 1.50
    , minMarginSafety = 0.30
    }

resolveStrategyConflict :: Strategy -> Strategy -> Conflict Strategy
resolveStrategyConflict a b
  | a == b = Agreement a
  | otherwise = Conflict a b
