module Application.Market.Access
  ( MarketAccessRoles (..)
  , MarketAccessService (..)
  , ResolvedMarket (..)
  , mkMarketAccessService
  ) where

import Application.Market.Roles (MarketArchive (..), SeedSource (..))

import Domain.Market.Access (MarketOwner, ownerFor)
import Domain.Market.Record (toStoredMarket)
import Domain.Market.Simulation (initialMarket)
import Domain.Market.Types (MarketActivity (Running), MarketId)
import Domain.SharedKernel (UserId)

data MarketAccessRoles = MarketAccessRoles
  { accessArchive :: !MarketArchive
  , accessSeeds :: !SeedSource
  }

data ResolvedMarket = ResolvedMarket
  { resolvedMarketId :: !MarketId
  , resolvedOwner :: !MarketOwner
  }
  deriving stock (Eq, Show)

newtype MarketAccessService = MarketAccessService
  { resolveMarket :: Maybe UserId -> IO ResolvedMarket
  }

mkMarketAccessService :: MarketAccessRoles -> MarketAccessService
mkMarketAccessService roles =
  MarketAccessService {resolveMarket = resolve . ownerFor}
  where
    archive = accessArchive roles
    resolve owner = do
      existing <- findMarket archive owner
      marketId <- maybe (openMarketFor owner) pure existing
      pure (ResolvedMarket marketId owner)
    openMarketFor owner = do
      seed <- nextSeed (accessSeeds roles)
      createMarket archive owner (toStoredMarket Running (initialMarket seed))
