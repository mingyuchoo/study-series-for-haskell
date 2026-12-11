module Application.Market.Simulation
  ( AdvanceOutcome (..)
  , BootedMarket (..)
  , MarketSimulationService (..)
  , SimulationRoles (..)
  , mkMarketSimulationService
  ) where

import Application.Market.Roles
  ( MarketArchive (..)
  , MarketFeed (..)
  , SaveOutcome (..)
  )

import Data.Traversable (for)

import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Record (StoredMarket (..), restoreMarket, toWriteBatch)
import Domain.Market.Simulation (MarketState, stepMarket)
import Domain.Market.Types (MarketActivity, MarketId)

data SimulationRoles = SimulationRoles
  { simulationArchive :: !MarketArchive
  , simulationFeed :: !MarketFeed
  }

data BootedMarket = BootedMarket
  { bootedState :: !MarketState
  , bootedActivity :: !MarketActivity
  }

data AdvanceOutcome
  = Advanced !MarketState
  | MarketRemoved

data MarketSimulationService = MarketSimulationService
  { bootMarket :: MarketId -> IO (Maybe BootedMarket)
  , advanceMarket :: MarketId -> MarketState -> IO AdvanceOutcome
  , changeActivity :: MarketId -> MarketActivity -> IO ()
  }

mkMarketSimulationService :: SimulationRoles -> MarketSimulationService
mkMarketSimulationService roles =
  MarketSimulationService
    { bootMarket = boot
    , advanceMarket = advance
    , changeActivity = persistActivity
    }
  where
    archive = simulationArchive roles
    publish = publishEvent (simulationFeed roles)
    boot marketId = do
      stored <- loadMarket archive marketId
      for stored $ \market -> do
        let booted = BootedMarket (restoreMarket market) (storedActivity market)
        publish marketId (MarketBooted (bootedState booted) (bootedActivity booted))
        pure booted
    advance marketId st = do
      let (next, delta) = stepMarket st
      outcome <- saveBatch archive (toWriteBatch marketId next delta)
      case outcome of
        MarketMissing -> pure MarketRemoved
        BatchSaved -> do
          publish marketId (MarketAdvanced next delta)
          pure (Advanced next)
    persistActivity marketId activity = do
      saveActivity archive marketId activity
      publish marketId (MarketActivityChanged activity)
