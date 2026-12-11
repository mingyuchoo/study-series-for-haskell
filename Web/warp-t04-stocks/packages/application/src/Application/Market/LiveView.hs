module Application.Market.LiveView
  ( LiveView (..)
  , isLive
  , liveSnapshot
  , observe
  ) where

import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Simulation (MarketState)
import Domain.Market.Types (MarketActivity (Running))

data LiveView
  = AwaitingBoot
  | Live !MarketState !MarketActivity
  | Unavailable
  deriving stock (Show)

observe :: MarketEvent -> LiveView -> LiveView
observe (MarketBooted market activity) _ = Live market activity
observe (MarketAdvanced market _) (Live _ activity) = Live market activity
observe (MarketAdvanced market _) _ = Live market Running
observe (MarketActivityChanged activity) (Live market _) = Live market activity
observe (MarketActivityChanged _) view = view

liveSnapshot :: LiveView -> Maybe (MarketState, MarketActivity)
liveSnapshot (Live market activity) = Just (market, activity)
liveSnapshot _ = Nothing

isLive :: LiveView -> Bool
isLive (Live _ _) = True
isLive _ = False
