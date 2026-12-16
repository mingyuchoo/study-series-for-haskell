module Application.MarketContextSpec
  ( spec
  ) where

import Application.Market.Access
  ( MarketAccessRoles (..)
  , MarketAccessService (..)
  , ResolvedMarket (..)
  , mkMarketAccessService
  )
import Application.Market.Control (MarketControlService (..), mkMarketControlService)
import Application.Market.Roles
  ( MarketArchive (..)
  , MarketFeed (..)
  , MarketRuntime (..)
  , SaveOutcome (..)
  , SeedSource (..)
  )
import Application.Market.Simulation
  ( AdvanceOutcome (..)
  , BootedMarket (..)
  , MarketSimulationService (..)
  , SimulationRoles (..)
  , mkMarketSimulationService
  )

import Control.Exception (SomeException, throwIO, try)

import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)

import Domain.Market.Access (AccessError (..), MarketOwner (..))
import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Record (toStoredMarket)
import Domain.Market.Simulation (MarketState (..), initialMarket)
import Domain.Market.Types (MarketActivity (..), MarketId (..))
import Domain.SharedKernel (UserId (..))

import Test.Hspec

emptyArchive :: MarketArchive
emptyArchive =
  MarketArchive
    { findMarket = \_ -> pure Nothing
    , createMarket = \_ _ -> pure (MarketId 1)
    , loadMarket = \_ -> pure Nothing
    , saveBatch = \_ -> pure BatchSaved
    , saveActivity = \_ _ -> pure ()
    }

advancedState :: AdvanceOutcome -> IO MarketState
advancedState (Advanced st) = pure st
advancedState MarketRemoved = fail "market was removed"

eventName :: MarketEvent -> String
eventName (MarketBooted _ _) = "booted"
eventName (MarketAdvanced _ _) = "advanced"
eventName (MarketActivityChanged _) = "activity"

spec :: Spec
spec = describe "Market contexts (fake roles)" $ do
  it "creates a market on first access and reuses it afterwards" $ do
    created <- newIORef (0 :: Int)
    markets <- newIORef []
    let archive =
          emptyArchive
            { findMarket = \owner -> lookup owner <$> readIORef markets
            , createMarket = \owner _ -> do
                n <- atomicModifyIORef' created (\c -> (c + 1, c + 1))
                modifyIORef' markets ((owner, MarketId n) :)
                pure (MarketId n)
            }
        access = mkMarketAccessService (MarketAccessRoles archive (SeedSource (pure 7)))
    first <- resolveMarket access (Just (UserId 5))
    second <- resolveMarket access (Just (UserId 5))
    guest <- resolveMarket access Nothing
    second `shouldBe` first
    resolvedOwner first `shouldBe` OwnedBy (UserId 5)
    resolvedOwner guest `shouldBe` Guest
    readIORef created `shouldReturn` 2

  it "boots a stored market and announces it" $ do
    published <- newIORef []
    let stored = toStoredMarket Paused (initialMarket 3)
        archive = emptyArchive {loadMarket = \_ -> pure (Just stored)}
        feed = MarketFeed (\_ event -> modifyIORef' published (eventName event :))
        simulation = mkMarketSimulationService (SimulationRoles archive feed)
    booted <- bootMarket simulation (MarketId 1)
    fmap bootedActivity booted `shouldBe` Just Paused
    readIORef published `shouldReturn` ["booted"]

  it "publishes a tick only after it has been saved" $ do
    events <- newIORef ([] :: [String])
    failSaves <- newIORef False
    let archive =
          emptyArchive
            { saveBatch = \_ -> do
                failing <- readIORef failSaves
                case failing of
                  True -> throwIO (userError "disk full")
                  False -> modifyIORef' events ("saved" :) >> pure BatchSaved
            }
        feed = MarketFeed (\_ event -> modifyIORef' events (eventName event :))
        simulation = mkMarketSimulationService (SimulationRoles archive feed)
    st1 <- advancedState =<< advanceMarket simulation (MarketId 1) (initialMarket 3)
    marketTicks st1 `shouldBe` 1
    reverse <$> readIORef events `shouldReturn` ["saved", "advanced"]
    writeIORef failSaves True
    outcome <- try (advanceMarket simulation (MarketId 1) st1 >>= advancedState)
    either (const True) (const False) (outcome :: Either SomeException MarketState)
      `shouldBe` True
    reverse <$> readIORef events `shouldReturn` ["saved", "advanced"]

  it "reports a removed market without publishing anything" $ do
    published <- newIORef (0 :: Int)
    let archive = emptyArchive {saveBatch = \_ -> pure MarketMissing}
        feed = MarketFeed (\_ _ -> modifyIORef' published (+ 1))
        simulation = mkMarketSimulationService (SimulationRoles archive feed)
    outcome <- advanceMarket simulation (MarketId 1) (initialMarket 3)
    case outcome of
      MarketRemoved -> pure ()
      Advanced _ -> expectationFailure "expected the market to be removed"
    readIORef published `shouldReturn` 0

  it "coalesces multi-tick batches into one save before publishing each tick" $ do
    events <- newIORef ([] :: [String])
    let archive =
          emptyArchive
            { saveBatch = \_ -> modifyIORef' events ("saved" :) >> pure BatchSaved
            }
        feed = MarketFeed (\_ event -> modifyIORef' events (eventName event :))
        simulation = mkMarketSimulationService (SimulationRoles archive feed)
    st4 <- advancedState =<< advanceMarketBatch simulation 4 (MarketId 1) (initialMarket 3)
    marketTicks st4 `shouldBe` 4
    reverse <$> readIORef events
      `shouldReturn` ["saved", "advanced", "advanced", "advanced", "advanced"]

  it "persists an activity change before announcing it" $ do
    events <- newIORef []
    let archive = emptyArchive {saveActivity = \_ activity -> modifyIORef' events (show activity :)}
        feed = MarketFeed (\_ event -> modifyIORef' events (eventName event :))
        simulation = mkMarketSimulationService (SimulationRoles archive feed)
    changeActivity simulation (MarketId 1) Paused
    reverse <$> readIORef events `shouldReturn` ["Paused", "activity"]

  it "lets only the owner pause a market" $ do
    calls <- newIORef []
    let control =
          mkMarketControlService
            (MarketRuntime (\marketId activity -> modifyIORef' calls ((marketId, activity) :)))
    setMarketActivity control (ResolvedMarket (MarketId 1) Guest) Paused
      `shouldReturn` Left GuestMarketReadOnly
    setMarketActivity control (ResolvedMarket (MarketId 2) (OwnedBy (UserId 9))) Paused
      `shouldReturn` Right ()
    readIORef calls `shouldReturn` [(MarketId 2, Paused)]
