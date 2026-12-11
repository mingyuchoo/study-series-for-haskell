module Application.MarketAccessService
  ( MarketAccessService (..)
  , ResolvedMarket (..)
  , mkMarketAccessService
  ) where

import Application.Ports (MarketRepositoryPort (..))

import Data.Word (Word32)

import Domain.MarketAccess (MarketOwner, ownerFor)
import Domain.MarketRecord (toStoredMarket)
import Domain.MarketTypes (MarketId)
import Domain.Simulation (initialMarket)

data ResolvedMarket = ResolvedMarket
  { resolvedMarketId :: !MarketId
  , resolvedOwner :: !MarketOwner
  }
  deriving stock (Eq, Show)

newtype MarketAccessService = MarketAccessService
  { resolveMarket :: Maybe Int -> IO ResolvedMarket
  }

mkMarketAccessService :: MarketRepositoryPort -> IO Word32 -> MarketAccessService
mkMarketAccessService repo nextSeed =
  MarketAccessService {resolveMarket = resolve}
  where
    resolve mUserId = do
      let owner = ownerFor mUserId
      existing <- repoFindMarket repo owner
      marketId <- maybe (createFor owner) pure existing
      pure (ResolvedMarket marketId owner)
    createFor owner = do
      seed <- nextSeed
      repoCreateMarket repo owner (toStoredMarket True (initialMarket seed))
