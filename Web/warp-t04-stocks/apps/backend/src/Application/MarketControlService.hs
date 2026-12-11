module Application.MarketControlService
  ( MarketControlService (..)
  , mkMarketControlService
  ) where

import Application.MarketAccessService (ResolvedMarket (..))
import Application.Ports (MarketRuntimePort (..))

import Domain.MarketAccess (AccessError, MarketAction (..), authorize)

newtype MarketControlService = MarketControlService
  { setMarketRunning :: ResolvedMarket -> Bool -> IO (Either AccessError ())
  }

mkMarketControlService :: MarketRuntimePort -> MarketControlService
mkMarketControlService runtime =
  MarketControlService {setMarketRunning = control}
  where
    control market running =
      traverse
        (const (runtimeSetRunning runtime (resolvedMarketId market) running))
        (authorize (resolvedOwner market) ControlMarket)
