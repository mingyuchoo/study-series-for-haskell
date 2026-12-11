module Adapters.Web.MarketStream
  ( streamMarket
  ) where

import Adapters.Web.JsonCodec
  ( encodeHelloEvent
  , encodeResyncEvent
  , encodeRunningEvent
  , encodeSessionEvent
  , encodeTickEvent
  , encodeUnavailableEvent
  )

import Application.Ports (MarketUpdate (..))

import Data.ByteString.Builder (Builder)
import Data.Foldable (for_)
import Data.Text qualified as T

import Domain.MarketTypes (TickDelta (..))
import Domain.Simulation (MarketState (..), knownStockCode)

import Infrastructure.Market.MarketBroadcast
  ( BroadcastEvent (..)
  , Subscription
  , SubscriptionSignal (..)
  , awaitSignal
  , awaitSnapshot
  , subscriptionId
  , subscriptionInitialFocus
  )

data StreamSink = StreamSink
  { sinkWrite :: Builder -> IO ()
  , sinkFlush :: IO ()
  }

data StreamState = StreamState
  { streamFocus :: !(Maybe T.Text)
  , streamCurrent :: !MarketState
  , streamTickMs :: !Double
  }

streamMarket :: (Builder -> IO ()) -> IO () -> Subscription -> IO ()
streamMarket write flush subscription = do
  let sink = StreamSink write flush
  snapshot <- awaitSnapshot subscription
  case snapshot of
    Nothing -> emit sink encodeUnavailableEvent
    Just (market, _) -> do
      emit sink (encodeHelloEvent (subscriptionId subscription) (marketTicks market))
      streamLoop sink subscription $
        StreamState
          { streamFocus = knownStockCode market (subscriptionInitialFocus subscription)
          , streamCurrent = market
          , streamTickMs = 0.0
          }

streamLoop :: StreamSink -> Subscription -> StreamState -> IO ()
streamLoop sink subscription st = do
  signal <- awaitSignal subscription
  case signal of
    SignalClosed -> emit sink encodeUnavailableEvent
    _ -> handleSignal sink st signal >>= streamLoop sink subscription

handleSignal :: StreamSink -> StreamState -> SubscriptionSignal -> IO StreamState
handleSignal sink st signal =
  case signal of
    SignalEvent (TickCostEvent tickMs) -> pure st {streamTickMs = tickMs}
    SignalEvent (UpdateEvent update) -> handleUpdate sink st update
    SignalFocus code -> pure st {streamFocus = knownStockCode (streamCurrent st) code}
    SignalResync market _ -> resync sink st market
    SignalClosed -> pure st

handleUpdate :: StreamSink -> StreamState -> MarketUpdate -> IO StreamState
handleUpdate sink st update =
  case update of
    MarketAdvanced market delta -> do
      emit sink (encodeTickEvent (streamTickMs st) (streamFocus st) delta)
      for_ (deltaSessionClose delta) $ \closed ->
        emit sink (encodeSessionEvent closed (marketSessionNo market))
      pure st {streamCurrent = market}
    MarketRunningChanged running -> do
      emit sink (encodeRunningEvent running)
      pure st
    MarketBooted market _ -> resync sink st market

resync :: StreamSink -> StreamState -> MarketState -> IO StreamState
resync sink st market = do
  emit sink (encodeResyncEvent (marketTicks market))
  pure st {streamCurrent = market}

emit :: StreamSink -> Builder -> IO ()
emit sink frame = sinkWrite sink frame >> sinkFlush sink
