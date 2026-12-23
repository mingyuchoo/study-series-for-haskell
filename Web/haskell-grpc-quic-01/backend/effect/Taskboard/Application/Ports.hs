{-| 유스케이스가 필요로 하는 부작용의 목록. 구현은 Infrastructure에 있습니다.

저장소의 실패는 예외로 전달하고, gRPC 경계(@Server.Service@)가 한곳에서 처리합니다.
-}
module Taskboard.Application.Ports (
    TaskRepository (..),
    SessionRepository (..),
    EventBus (..),
    MissedEvents (..),
    Clock,
    IdGenerator,
    TokenGenerator,
) where

import Control.Concurrent.STM (STM)
import Data.Text (Text)
import Data.Word (Word32)
import Taskboard.Domain

data TaskRepository = TaskRepository
    { list :: IO [Task]
    , find :: TaskId -> IO (Maybe Task)
    , insert :: Task -> IO ()
    , update :: Task -> Word32 -> IO Bool
    -- ^ 저장된 버전이 주어진 버전일 때만 갱신합니다. 갱신했으면 'True'.
    , delete :: TaskId -> IO Bool
    }

data SessionRepository = SessionRepository
    { insert :: SessionId -> Session -> IO ()
    , find :: SessionId -> IO (Maybe Session)
    , deleteAllOf :: Text -> IO ()
    , deleteExpired :: Timestamp -> IO ()
    }

-- | 구독자가 너무 느려 이벤트를 놓쳤습니다. 다시 구독해 스냅샷부터 받아야 합니다.
data MissedEvents = MissedEvents
    deriving stock (Eq, Show)

data EventBus = EventBus
    { publish :: TaskEvent -> IO ()
    , withSubscription :: forall a. (STM (Either MissedEvents TaskEvent) -> IO a) -> IO a
    -- ^ 구독은 주어진 동작이 끝날 때 함께 정리됩니다.
    }

type Clock = IO Timestamp

type IdGenerator = IO TaskId

type TokenGenerator = IO SessionToken
