module Saju.Domain.WealthSystem
  ( CycleSnapshot (..)
  , GrowthPolicy (..)
  , GrowthSummary (..)
  , Wealth
  , WealthSystem (..)
  , defaultGrowthPolicy
  , initialWealthSystem
  ) where

type Wealth = Double

data WealthSystem = WealthSystem
  { information :: Double
  , capability  :: Double
  , production  :: Double
  , assets      :: Double
  , governance  :: Double
  }
  deriving (Show, Eq)

data GrowthPolicy = GrowthPolicy
  { informationGrowthFactor    :: Double
  , infoToCapabilityRate       :: Double
  , capabilityToProductionRate :: Double
  , productionToAssetsRate     :: Double
  , assetsToGovernanceRate     :: Double
  }
  deriving (Show, Eq)

data CycleSnapshot = CycleSnapshot
  { snapshotCycle  :: Int
  , snapshotSystem :: WealthSystem
  }
  deriving (Show, Eq)

data GrowthSummary = GrowthSummary
  { totalCycles    :: Int
  , initialSystem  :: WealthSystem
  , finalSystem    :: WealthSystem
  , cycleSnapshots :: [CycleSnapshot]
  }
  deriving (Show, Eq)

defaultGrowthPolicy :: GrowthPolicy
defaultGrowthPolicy =
  GrowthPolicy
    { informationGrowthFactor = 1.10
    , infoToCapabilityRate = 0.05
    , capabilityToProductionRate = 0.08
    , productionToAssetsRate = 0.10
    , assetsToGovernanceRate = 0.03
    }

initialWealthSystem :: WealthSystem
initialWealthSystem =
  WealthSystem
    { information = 100.0
    , capability = 50.0
    , production = 40.0
    , assets = 30.0
    , governance = 20.0
    }
