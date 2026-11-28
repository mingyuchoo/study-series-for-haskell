module Saju.Domain.Diagnosis
  ( Strength (..)
  , Risk (..)
  , BalanceStatus (..)
  , DiagnosisReport (..)
  , classifyBalance
  )
where

data Strength
  = InformationInterpretation
  | Execution
  | Monetization
  | Governance
  | SystemThinking
  deriving (Show, Eq, Ord, Enum, Bounded)

data Risk
  = OverExpansion
  | ResourceOverload
  | DecisionConflict
  | ControlPressure
  deriving (Show, Eq, Ord, Enum, Bounded)

data BalanceStatus
  = Balanced
  | ModerateImbalance
  | HighImbalance
  deriving (Show, Eq, Ord)

data DiagnosisReport = DiagnosisReport
  { diagnosedStrengths :: [Strength]
  , diagnosedRisks :: [Risk]
  , balanceStatus :: BalanceStatus
  }
  deriving (Show, Eq)

classifyBalance :: [Risk] -> BalanceStatus
classifyBalance [] = Balanced
classifyBalance [_] = ModerateImbalance
classifyBalance _ = HighImbalance
