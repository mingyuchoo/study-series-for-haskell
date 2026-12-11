module Infrastructure.Market.MarketBroadcast
  ( MarketBroadcast
  , closeMarket
  , forgetMarket
  , marketFeedFor
  , newMarketBroadcast
  , prepareMarket
  , publishTickCost
  , requestFocus
  , withViewer
  ) where

import Application.Market.LiveView (LiveView (..), isLive, liveSnapshot, observe)
import Application.Market.Roles
  ( FeedEvent (..)
  , MarketFeed (..)
  , Viewer (..)
  , ViewerSignal (..)
  )

import Control.Applicative ((<|>))
import Control.Concurrent.STM
  ( STM
  , TBQueue
  , TQueue
  , TVar
  , atomically
  , check
  , flushTBQueue
  , isFullTBQueue
  , modifyTVar'
  , newTBQueueIO
  , newTQueueIO
  , newTVar
  , newTVarIO
  , readTBQueue
  , readTQueue
  , readTVar
  , retry
  , writeTBQueue
  , writeTQueue
  , writeTVar
  )
import Control.Exception (bracket)
import Control.Monad (when)

import Data.Foldable (traverse_)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUIDv4

import Domain.Market.Event (MarketEvent)
import Domain.Market.Simulation (MarketState)
import Domain.Market.Types (MarketActivity, MarketId)

import Numeric.Natural (Natural)

data Subscriber = Subscriber
  { subscriberEvents :: !(TBQueue FeedEvent)
  , subscriberOverflowed :: !(TVar Bool)
  , subscriberFocusRequests :: !(TQueue (Maybe T.Text))
  }

data MarketHub = MarketHub
  { hubView :: !(TVar LiveView)
  , hubSubscribers :: !(TVar (Map.Map T.Text Subscriber))
  }

data MarketBroadcast = MarketBroadcast
  { broadcastHubs :: !(TVar (Map.Map MarketId MarketHub))
  , broadcastQueueCapacity :: !Natural
  }

newMarketBroadcast :: Natural -> IO MarketBroadcast
newMarketBroadcast capacity = do
  hubs <- newTVarIO Map.empty
  pure MarketBroadcast {broadcastHubs = hubs, broadcastQueueCapacity = capacity}

marketFeedFor :: MarketBroadcast -> MarketFeed
marketFeedFor broadcast = MarketFeed {publishEvent = publishMarketEvent broadcast}

publishMarketEvent :: MarketBroadcast -> MarketId -> MarketEvent -> IO ()
publishMarketEvent broadcast marketId event =
  atomically $ do
    hub <- hubFor broadcast marketId
    modifyTVar' (hubView hub) (observe event)
    offerToAll hub (MarketEventPublished event)

publishTickCost :: MarketBroadcast -> MarketId -> Double -> IO ()
publishTickCost broadcast marketId tickMs =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    traverse_ (`offerToAll` TickCostMeasured tickMs) (Map.lookup marketId hubs)

offerToAll :: MarketHub -> FeedEvent -> STM ()
offerToAll hub event =
  readTVar (hubSubscribers hub) >>= traverse_ (offer event)

offer :: FeedEvent -> Subscriber -> STM ()
offer event subscriber = do
  full <- isFullTBQueue (subscriberEvents subscriber)
  case full of
    True -> writeTVar (subscriberOverflowed subscriber) True
    False -> writeTBQueue (subscriberEvents subscriber) event

hubFor :: MarketBroadcast -> MarketId -> STM MarketHub
hubFor broadcast marketId = do
  hubs <- readTVar (broadcastHubs broadcast)
  case Map.lookup marketId hubs of
    Just hub -> pure hub
    Nothing -> do
      hub <- MarketHub <$> newTVar AwaitingBoot <*> newTVar Map.empty
      writeTVar (broadcastHubs broadcast) (Map.insert marketId hub hubs)
      pure hub

prepareMarket :: MarketBroadcast -> MarketId -> IO ()
prepareMarket broadcast marketId = settleHub broadcast marketId AwaitingBoot

forgetMarket :: MarketBroadcast -> MarketId -> IO ()
forgetMarket broadcast marketId = settleHub broadcast marketId AwaitingBoot

closeMarket :: MarketBroadcast -> MarketId -> IO ()
closeMarket broadcast marketId = settleHub broadcast marketId Unavailable

settleHub :: MarketBroadcast -> MarketId -> LiveView -> IO ()
settleHub broadcast marketId view =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    traverse_
      (\hub -> writeTVar (hubView hub) view >> dropHubIfIdle broadcast marketId hub)
      (Map.lookup marketId hubs)

dropHubIfIdle :: MarketBroadcast -> MarketId -> MarketHub -> STM ()
dropHubIfIdle broadcast marketId hub = do
  subscribers <- readTVar (hubSubscribers hub)
  view <- readTVar (hubView hub)
  when (Map.null subscribers && not (isLive view)) $
    modifyTVar' (broadcastHubs broadcast) (Map.delete marketId)

withViewer :: MarketBroadcast -> MarketId -> Maybe T.Text -> (Viewer -> IO a) -> IO a
withViewer broadcast marketId initialFocus useViewer =
  bracket subscribe unsubscribe (useViewer . viewerOf)
  where
    subscribe = do
      sid <- UUID.toText <$> UUIDv4.nextRandom
      subscriber <-
        Subscriber
          <$> newTBQueueIO (broadcastQueueCapacity broadcast)
          <*> newTVarIO False
          <*> newTQueueIO
      hub <- atomically $ do
        hub <- hubFor broadcast marketId
        modifyTVar' (hubSubscribers hub) (Map.insert sid subscriber)
        pure hub
      pure (sid, hub, subscriber)
    unsubscribe (sid, hub, _) =
      atomically $ do
        modifyTVar' (hubSubscribers hub) (Map.delete sid)
        dropHubIfIdle broadcast marketId hub
    viewerOf (sid, hub, subscriber) =
      Viewer
        { viewerId = sid
        , viewerInitialFocus = initialFocus
        , awaitSnapshot = atomically (snapshotFor hub subscriber)
        , awaitSignal = atomically (signalFor hub subscriber)
        }

requestFocus :: MarketBroadcast -> MarketId -> T.Text -> Maybe T.Text -> IO Bool
requestFocus broadcast marketId sid code =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    subscribers <-
      maybe (pure Map.empty) (readTVar . hubSubscribers) (Map.lookup marketId hubs)
    case Map.lookup sid subscribers of
      Nothing -> pure False
      Just subscriber -> writeTQueue (subscriberFocusRequests subscriber) code >> pure True

snapshotFor :: MarketHub -> Subscriber -> STM (Maybe (MarketState, MarketActivity))
snapshotFor hub subscriber = do
  view <- readTVar (hubView hub)
  case view of
    AwaitingBoot -> retry
    Unavailable -> pure Nothing
    Live market activity -> do
      discardBacklog subscriber
      pure (Just (market, activity))

signalFor :: MarketHub -> Subscriber -> STM ViewerSignal
signalFor hub subscriber =
  resyncSignal <|> focusSignal <|> eventSignal <|> closedSignal
  where
    resyncSignal = do
      readTVar (subscriberOverflowed subscriber) >>= check
      view <- readTVar (hubView hub)
      case liveSnapshot view of
        Just (market, activity) -> discardBacklog subscriber >> pure (SignalResync market activity)
        Nothing -> retry
    focusSignal = SignalFocus <$> readTQueue (subscriberFocusRequests subscriber)
    eventSignal = SignalEvent <$> readTBQueue (subscriberEvents subscriber)
    closedSignal = do
      view <- readTVar (hubView hub)
      case view of
        Unavailable -> pure SignalClosed
        _ -> retry

discardBacklog :: Subscriber -> STM ()
discardBacklog subscriber = do
  _ <- flushTBQueue (subscriberEvents subscriber)
  writeTVar (subscriberOverflowed subscriber) False
