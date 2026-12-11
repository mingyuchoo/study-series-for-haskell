module Application.Market.Control
  ( MarketControlService (..)
  , mkMarketControlService
  ) where

import Application.Market.Access (ResolvedMarket (..))
import Application.Market.Roles (MarketRuntime (..))

import Domain.Market.Access (AccessError, MarketAction (..), authorize)
import Domain.Market.Types (MarketActivity)

newtype MarketControlService = MarketControlService
  { setMarketActivity :: ResolvedMarket -> MarketActivity -> IO (Either AccessError ())
  }

mkMarketControlService :: MarketRuntime -> MarketControlService
mkMarketControlService runtime =
  MarketControlService {setMarketActivity = control}
  where
    control market activity =
      traverse
        (const (requestActivity runtime (resolvedMarketId market) activity))
        (authorize (resolvedOwner market) ControlMarket)
