module Domain.Market.Event
  ( MarketEvent (..)
  ) where

import Domain.Market.Simulation (MarketState)
import Domain.Market.Types (MarketActivity, TickDelta)

data MarketEvent
  = MarketBooted !MarketState !MarketActivity
  | MarketAdvanced !MarketState !TickDelta
  | MarketActivityChanged !MarketActivity
  deriving stock (Show)
