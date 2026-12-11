module Application.MarketSimulationService
  ( AdvanceOutcome (..)
  , BootedMarket (..)
  , MarketSimulationService (..)
  , mkMarketSimulationService
  ) where

import Application.Ports
  ( MarketFeedPort (..)
  , MarketRepositoryPort (..)
  , MarketUpdate (..)
  , SaveOutcome (..)
  )

import Data.Traversable (for)

import Domain.MarketRecord (StoredMarket (..), restoreMarket, toWriteBatch)
import Domain.MarketTypes (MarketId)
import Domain.Simulation (MarketState, stepMarket)

data BootedMarket = BootedMarket
  { bootedState :: !MarketState
  , bootedRunning :: !Bool
  }

data AdvanceOutcome
  = Advanced !MarketState
  | MarketRemoved

data MarketSimulationService = MarketSimulationService
  { bootMarket :: MarketId -> IO (Maybe BootedMarket)
  , advanceMarket :: MarketId -> MarketState -> IO AdvanceOutcome
  , changeRunning :: MarketId -> Bool -> IO ()
  }

mkMarketSimulationService
  :: MarketRepositoryPort -> MarketFeedPort -> MarketSimulationService
mkMarketSimulationService repo feed =
  MarketSimulationService
    { bootMarket = boot
    , advanceMarket = advance
    , changeRunning = persistRunning
    }
  where
    boot marketId = do
      stored <- repoLoadMarket repo marketId
      for stored $ \market -> do
        let booted = BootedMarket (restoreMarket market) (storedRunning market)
        feedPublish feed marketId (MarketBooted (bootedState booted) (bootedRunning booted))
        pure booted
    advance marketId st = do
      let (next, delta) = stepMarket st
      outcome <- repoSaveBatch repo (toWriteBatch marketId next delta)
      case outcome of
        MarketMissing -> pure MarketRemoved
        BatchSaved -> do
          feedPublish feed marketId (MarketAdvanced next delta)
          pure (Advanced next)
    persistRunning marketId running = do
      repoSaveRunning repo marketId running
      feedPublish feed marketId (MarketRunningChanged running)
