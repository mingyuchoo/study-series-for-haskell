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

import Data.Foldable (traverse_)
import Data.Traversable (for)

import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Record
  ( StoredMarket (..)
  , coalesceWriteBatches
  , restoreMarket
  , toWriteBatch
  )
import Domain.Market.Simulation (MarketState, stepMarket, stepMarketBatch)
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
  , advanceMarketBatch :: Int -> MarketId -> MarketState -> IO AdvanceOutcome
  , changeActivity :: MarketId -> MarketActivity -> IO ()
  }

mkMarketSimulationService :: SimulationRoles -> MarketSimulationService
mkMarketSimulationService roles =
  MarketSimulationService
    { bootMarket = boot
    , advanceMarket = advanceSingle
    , advanceMarketBatch = advanceBatch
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
    advanceSingle marketId st = do
      let (next, delta) = stepMarket st
      outcome <- saveBatch archive (toWriteBatch marketId next delta)
      case outcome of
        MarketMissing -> pure MarketRemoved
        BatchSaved -> do
          publish marketId (MarketAdvanced next delta)
          pure (Advanced next)
    advanceBatch batchTicks marketId st
      | batchTicks <= 1 = advanceSingle marketId st
      | otherwise =
          let steps = stepMarketBatch batchTicks st
              batches = [toWriteBatch marketId next delta | (next, delta) <- steps]
           in case (coalesceWriteBatches batches, reverse steps) of
                (Just merged, (finalState, _) : _) -> do
                  outcome <- saveBatch archive merged
                  case outcome of
                    MarketMissing -> pure MarketRemoved
                    BatchSaved -> do
                      traverse_ (\(next, delta) -> publish marketId (MarketAdvanced next delta)) steps
                      pure (Advanced finalState)
                _ -> advanceSingle marketId st
    persistActivity marketId activity = do
      saveActivity archive marketId activity
      publish marketId (MarketActivityChanged activity)
