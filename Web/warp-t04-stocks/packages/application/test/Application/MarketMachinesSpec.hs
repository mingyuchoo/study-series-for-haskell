{-# LANGUAGE OverloadedStrings #-}

module Application.MarketMachinesSpec
  ( spec
  ) where

import Application.Market.LiveView (LiveView (..), isLive, liveSnapshot, observe)
import Application.Market.Roles (FeedEvent (..), ViewerSignal (..))
import Application.Market.Runner
  ( Runner (..)
  , RunnerEffect (..)
  , RunnerEvent (..)
  , Schedule (..)
  , TickCost (..)
  , bootRunner
  , bootRunnerWithInterval
  , microsUntil
  , runnerActivity
  , runnerDeadline
  , stepRunner
  , tickIntervalNs
  , tickIntervalNsFor
  )
import Application.Market.Stream
  ( Stream (..)
  , StreamFrame (..)
  , StreamInput (..)
  , StreamView (..)
  , openStream
  , stepStream
  )

import Data.Maybe (isJust)
import Data.Text qualified as T

import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Simulation (MarketState (..), initialMarket, stepMarket)
import Domain.Market.Types
  ( MarketActivity (..)
  , SessionClose (..)
  , TickDelta (..)
  , closeSeconds
  , ticksPerSecond
  )

import Test.Hspec

market0 :: MarketState
market0 = initialMarket 5

marketAt :: Int -> MarketState
marketAt ticks = market0 {marketTicks = ticks}

isStreaming :: Stream -> Bool
isStreaming (Streaming _) = True
isStreaming _ = False

streamFocus :: Stream -> Maybe (Maybe T.Text)
streamFocus (Streaming view) = Just (viewFocus view)
streamFocus _ = Nothing

connected :: Stream
connected = fst (stepStream (openStream "viewer-1" (Just "LUMO")) (SnapshotLoaded (Just market0)))

spec :: Spec
spec = do
  describe "Application.Market.Runner" $ do
    it "schedules the first tick one interval after booting a running market" $ do
      let runner = bootRunner 1000 Running market0
      runnerDeadline runner `shouldBe` Just (1000 + tickIntervalNs)
      runnerActivity runner `shouldBe` Running

    it "keeps a paused market idle" $ do
      let runner = bootRunner 1000 Paused market0
      runnerSchedule runner `shouldBe` Idle
      runnerActivity runner `shouldBe` Paused

    it "pauses and resumes with a fresh deadline" $ do
      let running = bootRunner 0 Running market0
          (paused, pauseEffects) = stepRunner running (ActivityApplied 10 Paused)
          (resumed, resumeEffects) = stepRunner paused (ActivityApplied 500 Running)
          (stillRunning, _) = stepRunner resumed (ActivityApplied 900 Running)
      runnerSchedule paused `shouldBe` Idle
      runnerDeadline resumed `shouldBe` Just (500 + tickIntervalNs)
      runnerDeadline stillRunning `shouldBe` runnerDeadline resumed
      (pauseEffects, resumeEffects) `shouldBe` ([], [])

    it "keeps a steady cadence and catches up after an overrun" $ do
      let runner = bootRunner 0 Running market0
          (onTime, _) = stepRunner runner (TickCompleted 0 1 (marketAt 1))
          (late, _) = stepRunner onTime (TickFailed (10 * tickIntervalNs))
      runnerDeadline onTime `shouldBe` Just (2 * tickIntervalNs)
      runnerDeadline late `shouldBe` Just (11 * tickIntervalNs)
      marketTicks (runnerMarket late) `shouldBe` 1

    it "reports the average tick cost once per pulse and resets it" $ do
      let ms = 1000000
          tickAt n runner = fst (stepRunner runner (TickCompleted 0 (fromIntegral n * ms) (marketAt n)))
          beforePulse =
            foldr tickAt (bootRunner 0 Running market0) [ticksPerSecond - 1, ticksPerSecond - 2 .. 1]
          (afterPulse, effects) =
            stepRunner beforePulse (TickCompleted 0 (2 * ms) (marketAt ticksPerSecond))
      costTicks (runnerCost beforePulse) `shouldBe` ticksPerSecond - 1
      runnerCost afterPulse `shouldBe` TickCost 0.0 0
      case effects of
        [ReportTickCost averageMs] -> averageMs `shouldSatisfy` (> 0)
        other -> expectationFailure ("expected one cost report, got " <> show other)

    it "converts deadlines to non-negative waits" $ do
      microsUntil 0 5000 `shouldBe` 5
      microsUntil 9000 5000 `shouldBe` 0

    it "schedules ticks using a custom cadence when configured" $ do
      let interval = tickIntervalNsFor 20
          runner = bootRunnerWithInterval interval 1000 Running market0
          (next, _) = stepRunner runner (TickCompleted 1000 2000 (marketAt 1))
      runnerDeadline runner `shouldBe` Just (1000 + interval)
      runnerDeadline next `shouldBe` Just (1000 + 2 * interval)

  describe "Application.Market.LiveView" $ do
    it "goes live when the market boots and follows its ticks" $ do
      let (market1, delta) = stepMarket market0
          view =
            observe
              (MarketAdvanced market1 delta)
              (observe (MarketBooted market0 Paused) AwaitingBoot)
      fmap (marketTicks . fst) (liveSnapshot view) `shouldBe` Just 1
      fmap snd (liveSnapshot view) `shouldBe` Just Paused

    it "tracks activity changes only while live" $ do
      let live = observe (MarketBooted market0 Running) AwaitingBoot
      fmap snd (liveSnapshot (observe (MarketActivityChanged Paused) live))
        `shouldBe` Just Paused
      isLive (observe (MarketActivityChanged Paused) Unavailable) `shouldBe` False
      isLive (observe (MarketActivityChanged Paused) AwaitingBoot) `shouldBe` False

  describe "Application.Market.Stream" $ do
    it "ends with an unavailable frame when no snapshot can be loaded" $ do
      let (next, frames) = stepStream (openStream "viewer-1" Nothing) (SnapshotLoaded Nothing)
      isStreaming next `shouldBe` False
      frames `shouldBe` [UnavailableFrame]

    it "greets the viewer and keeps only a listed focus" $ do
      let (_, frames) = stepStream (openStream "viewer-1" (Just "LUMO")) (SnapshotLoaded (Just market0))
          (unlisted, _) = stepStream (openStream "viewer-1" (Just "NOPE")) (SnapshotLoaded (Just market0))
      frames `shouldBe` [HelloFrame "viewer-1" 0]
      streamFocus connected `shouldBe` Just (Just "LUMO")
      streamFocus unlisted `shouldBe` Just Nothing

    it "emits a tick frame with the latest tick cost and focus" $ do
      let (market1, delta) = stepMarket market0
          (costed, costFrames) = stepStream connected (SignalReceived (SignalEvent (TickCostMeasured 1.5)))
          (_, frames) =
            stepStream
              costed
              (SignalReceived (SignalEvent (MarketEventPublished (MarketAdvanced market1 delta))))
      costFrames `shouldBe` []
      frames `shouldBe` [TickFrame 1.5 (Just "LUMO") delta]

    it "adds a session frame on the closing tick" $ do
      let (market1, delta) = stepMarket market0 {marketClock = closeSeconds - 1}
          (_, frames) =
            stepStream
              connected
              (SignalReceived (SignalEvent (MarketEventPublished (MarketAdvanced market1 delta))))
      isJust (deltaSessionClose delta) `shouldBe` True
      map frameKind frames `shouldBe` ["tick", "session"]
      [closedSessionNo closed | SessionFrame closed _ <- frames] `shouldBe` [1]

    it "relays activity changes, resyncs, and closes" $ do
      let (_, activityFrames) =
            stepStream
              connected
              (SignalReceived (SignalEvent (MarketEventPublished (MarketActivityChanged Paused))))
          (_, resyncFrames) = stepStream connected (SignalReceived (SignalResync (marketAt 9) Running))
          (closed, closeFrames) = stepStream connected (SignalReceived SignalClosed)
      activityFrames `shouldBe` [ActivityFrame Paused]
      resyncFrames `shouldBe` [ResyncFrame 9]
      closeFrames `shouldBe` [UnavailableFrame]
      isStreaming closed `shouldBe` False

    it "refocuses only on listed stocks" $ do
      let (refocused, _) = stepStream connected (SignalReceived (SignalFocus (Just "NVSM")))
          (cleared, _) = stepStream connected (SignalReceived (SignalFocus (Just "ZZZZ")))
      streamFocus refocused `shouldBe` Just (Just "NVSM")
      streamFocus cleared `shouldBe` Just Nothing

frameKind :: StreamFrame -> String
frameKind (HelloFrame _ _) = "hello"
frameKind (TickFrame {}) = "tick"
frameKind (SessionFrame _ _) = "session"
frameKind (ActivityFrame _) = "activity"
frameKind (ResyncFrame _) = "resync"
frameKind UnavailableFrame = "unavailable"
