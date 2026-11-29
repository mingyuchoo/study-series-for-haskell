module Saju.Domain.ValueFlow
  ( Asset (..)
  , Decision (..)
  , Governance (..)
  , Information (..)
  , Mind (..)
  , Product (..)
  , exampleInfo
  ) where

data Information = Information
  { knowledge :: Double
  , insight   :: Double
  }
  deriving (Show, Eq)

data Mind = Mind
  { understanding :: Double
  , judgment      :: Double
  }
  deriving (Show, Eq)

data Decision = Decision
  { confidence :: Double
  , quality    :: Double
  }
  deriving (Show, Eq)

data Product = Product
  { productivity :: Double
  , usefulness   :: Double
  }
  deriving (Show, Eq)

data Asset = Asset
  { cashFlow  :: Double
  , ownership :: Double
  }
  deriving (Show, Eq)

data Governance = MkGovernance
  { controlCapacity :: Double
  , responsibility  :: Double
  , stability       :: Double
  }
  deriving (Show, Eq)

exampleInfo :: Information
exampleInfo =
  Information
    { knowledge = 100
    , insight = 120
    }
