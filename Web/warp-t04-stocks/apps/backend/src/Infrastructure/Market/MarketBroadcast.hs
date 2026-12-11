module Infrastructure.Market.MarketBroadcast
  ( BroadcastEvent (..)
  , MarketBroadcast
  , Subscription
  , SubscriptionSignal (..)
  , awaitSignal
  , awaitSnapshot
  , closeMarket
  , currentMarketState
  , feedPortFor
  , forgetMarket
  , prepareMarket
  , newMarketBroadcast
  , publishTickCost
  , requestFocus
  , subscriptionId
  , subscriptionInitialFocus
  , withSubscription
  ) where

import Application.Ports (MarketFeedPort (..), MarketUpdate (..))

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

import Domain.MarketTypes (MarketId)
import Domain.Simulation (MarketState)

import Numeric.Natural (Natural)

data BroadcastEvent
  = UpdateEvent !MarketUpdate
  | TickCostEvent !Double

data SubscriptionSignal
  = SignalEvent !BroadcastEvent
  | SignalFocus !(Maybe T.Text)
  | SignalResync !MarketState !Bool
  | SignalClosed

data HubState
  = HubPending
  | HubLive !MarketState !Bool
  | HubClosed

data Subscriber = Subscriber
  { subscriberEvents :: !(TBQueue BroadcastEvent)
  , subscriberOverflowed :: !(TVar Bool)
  , subscriberFocusRequests :: !(TQueue (Maybe T.Text))
  }

data MarketHub = MarketHub
  { hubState :: !(TVar HubState)
  , hubSubscribers :: !(TVar (Map.Map T.Text Subscriber))
  }

data MarketBroadcast = MarketBroadcast
  { broadcastHubs :: !(TVar (Map.Map MarketId MarketHub))
  , broadcastQueueCapacity :: !Natural
  }

data Subscription = Subscription
  { subscriptionId :: !T.Text
  , subscriptionInitialFocus :: !(Maybe T.Text)
  , subscriptionHub :: !MarketHub
  , subscriptionSubscriber :: !Subscriber
  }

newMarketBroadcast :: Natural -> IO MarketBroadcast
newMarketBroadcast capacity = do
  hubs <- newTVarIO Map.empty
  pure MarketBroadcast {broadcastHubs = hubs, broadcastQueueCapacity = capacity}

feedPortFor :: MarketBroadcast -> MarketFeedPort
feedPortFor broadcast = MarketFeedPort {feedPublish = publishUpdate broadcast}

publishUpdate :: MarketBroadcast -> MarketId -> MarketUpdate -> IO ()
publishUpdate broadcast marketId update =
  atomically $ do
    hub <- hubFor broadcast marketId
    modifyTVar' (hubState hub) (applyUpdate update)
    offerToAll hub (UpdateEvent update)

publishTickCost :: MarketBroadcast -> MarketId -> Double -> IO ()
publishTickCost broadcast marketId tickMs =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    traverse_ (`offerToAll` TickCostEvent tickMs) (Map.lookup marketId hubs)

applyUpdate :: MarketUpdate -> HubState -> HubState
applyUpdate (MarketBooted st running) _ = HubLive st running
applyUpdate (MarketAdvanced st _) (HubLive _ running) = HubLive st running
applyUpdate (MarketAdvanced st _) _ = HubLive st True
applyUpdate (MarketRunningChanged running) (HubLive st _) = HubLive st running
applyUpdate (MarketRunningChanged _) state = state

liveSnapshot :: HubState -> Maybe (MarketState, Bool)
liveSnapshot (HubLive st running) = Just (st, running)
liveSnapshot _ = Nothing

offerToAll :: MarketHub -> BroadcastEvent -> STM ()
offerToAll hub event =
  readTVar (hubSubscribers hub) >>= traverse_ (offer event)

offer :: BroadcastEvent -> Subscriber -> STM ()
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
      hub <- MarketHub <$> newTVar HubPending <*> newTVar Map.empty
      writeTVar (broadcastHubs broadcast) (Map.insert marketId hub hubs)
      pure hub

prepareMarket :: MarketBroadcast -> MarketId -> IO ()
prepareMarket broadcast marketId = settleHub broadcast marketId HubPending

forgetMarket :: MarketBroadcast -> MarketId -> IO ()
forgetMarket broadcast marketId = settleHub broadcast marketId HubPending

closeMarket :: MarketBroadcast -> MarketId -> IO ()
closeMarket broadcast marketId = settleHub broadcast marketId HubClosed

settleHub :: MarketBroadcast -> MarketId -> HubState -> IO ()
settleHub broadcast marketId state =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    traverse_
      (\hub -> writeTVar (hubState hub) state >> dropHubIfIdle broadcast marketId hub)
      (Map.lookup marketId hubs)

dropHubIfIdle :: MarketBroadcast -> MarketId -> MarketHub -> STM ()
dropHubIfIdle broadcast marketId hub = do
  subscribers <- readTVar (hubSubscribers hub)
  state <- readTVar (hubState hub)
  when (Map.null subscribers && null (liveSnapshot state)) $
    modifyTVar' (broadcastHubs broadcast) (Map.delete marketId)

currentMarketState :: MarketBroadcast -> MarketId -> IO (Maybe MarketState)
currentMarketState broadcast marketId =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    case Map.lookup marketId hubs of
      Nothing -> pure Nothing
      Just hub -> fmap fst . liveSnapshot <$> readTVar (hubState hub)

withSubscription
  :: MarketBroadcast -> MarketId -> Maybe T.Text -> (Subscription -> IO a) -> IO a
withSubscription broadcast marketId initialFocus =
  bracket subscribe unsubscribe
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
      pure
        Subscription
          { subscriptionId = sid
          , subscriptionInitialFocus = initialFocus
          , subscriptionHub = hub
          , subscriptionSubscriber = subscriber
          }
    unsubscribe subscription =
      atomically $ do
        let hub = subscriptionHub subscription
        modifyTVar' (hubSubscribers hub) (Map.delete (subscriptionId subscription))
        dropHubIfIdle broadcast marketId hub

requestFocus :: MarketBroadcast -> MarketId -> T.Text -> Maybe T.Text -> IO Bool
requestFocus broadcast marketId sid code =
  atomically $ do
    hubs <- readTVar (broadcastHubs broadcast)
    subscribers <-
      maybe (pure Map.empty) (readTVar . hubSubscribers) (Map.lookup marketId hubs)
    case Map.lookup sid subscribers of
      Nothing -> pure False
      Just subscriber -> writeTQueue (subscriberFocusRequests subscriber) code >> pure True

awaitSnapshot :: Subscription -> IO (Maybe (MarketState, Bool))
awaitSnapshot subscription =
  atomically $ do
    state <- readTVar (hubState (subscriptionHub subscription))
    case state of
      HubPending -> retry
      HubClosed -> pure Nothing
      HubLive st running -> do
        let subscriber = subscriptionSubscriber subscription
        _ <- flushTBQueue (subscriberEvents subscriber)
        writeTVar (subscriberOverflowed subscriber) False
        pure (Just (st, running))

awaitSignal :: Subscription -> IO SubscriptionSignal
awaitSignal subscription =
  atomically (resyncSignal <|> focusSignal <|> eventSignal <|> closedSignal)
  where
    subscriber = subscriptionSubscriber subscription
    resyncSignal = do
      readTVar (subscriberOverflowed subscriber) >>= check
      state <- readTVar (hubState (subscriptionHub subscription))
      case state of
        HubLive st running -> do
          writeTVar (subscriberOverflowed subscriber) False
          _ <- flushTBQueue (subscriberEvents subscriber)
          pure (SignalResync st running)
        _ -> retry
    focusSignal = SignalFocus <$> readTQueue (subscriberFocusRequests subscriber)
    eventSignal = SignalEvent <$> readTBQueue (subscriberEvents subscriber)
    closedSignal = do
      state <- readTVar (hubState (subscriptionHub subscription))
      case state of
        HubClosed -> pure SignalClosed
        _ -> retry
