-- | 프로세스 안의 이벤트 버스.
module Taskboard.Infrastructure.EventBus (newBroadcastBus) where

import Control.Concurrent.STM
import Control.Exception (bracket)
import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Numeric.Natural (Natural)
import Taskboard.Application.Ports (EventBus (..), MissedEvents (..))
import Taskboard.Domain (TaskEvent)

data Subscriber = Subscriber
    { queue :: TBQueue TaskEvent
    , missed :: TVar Bool
    }

{-| 구독자마다 정해진 크기의 대기열을 둡니다. 느린 구독자 때문에 쓰기가 멈추거나 메모리가
계속 늘지 않도록, 대기열이 차면 그 구독자만 'MissedEvents'로 끝냅니다.
-}
newBroadcastBus :: Natural -> IO EventBus
newBroadcastBus capacity = do
    subscribers <- newTVarIO (Map.empty :: Map.Map Int Subscriber)
    let add = atomically $ do
            subscriber <- Subscriber <$> newTBQueue capacity <*> newTVar False
            key <- maybe 0 ((+ 1) . fst) . Map.lookupMax <$> readTVar subscribers
            modifyTVar' subscribers (Map.insert key subscriber)
            pure (key, subscriber)
        remove (key, _) = atomically (modifyTVar' subscribers (Map.delete key))
        send event subscriber = do
            full <- isFullTBQueue subscriber.queue
            if full then writeTVar subscriber.missed True else writeTBQueue subscriber.queue event
        next subscriber = do
            late <- readTVar subscriber.missed
            if late
                then pure (Left MissedEvents)
                else Right <$> ((:) <$> readTBQueue subscriber.queue <*> flushTBQueue subscriber.queue)
    pure
        EventBus
            { publish = \event -> atomically $ do
                current <- readTVar subscribers
                forM_ current (send event)
            , withSubscription = \body -> bracket add remove (body . next . snd)
            }
