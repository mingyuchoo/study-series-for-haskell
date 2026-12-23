{-| 유스케이스. "읽기(포트) → 순수 결정(도메인) → 쓰기(포트) → 이벤트 발행" 순서로
부작용을 조율합니다. SQLite, gRPC, HTTP 같은 구체 기술은 알지 못합니다.

발행은 저장소에 맡겨 이벤트 순서가 저장 순서와 같도록 합니다. 여기서 잠그지 않으므로 여러
요청의 쓰기를 저장소가 한 번에 확정할 수 있습니다.
-}
module Taskboard.Application.Tasks (
    Tasks (..),
    AppError (..),
    create,
    list,
    changeStatus,
    delete,
    watch,
) where

import Control.Concurrent.STM (STM)
import Data.Text (Text)
import Data.Word (Word32)
import Taskboard.Application.Ports (Clock, EventBus (..), IdGenerator, MissedEvents, TaskRepository (..))
import Taskboard.Domain (
    DomainError (..),
    NewTask (..),
    Task (..),
    TaskEvent,
    TaskStatus,
    parseTaskId,
    parseTitle,
 )
import Taskboard.Domain qualified as Domain

data AppError
    = Domain DomainError
    | NotFound
    deriving stock (Eq, Show)

data Tasks = Tasks
    { repository :: TaskRepository
    , events :: EventBus
    , clock :: Clock
    , nextId :: IdGenerator
    }

create :: Tasks -> Text -> Text -> IO (Either AppError Task)
create tasks rawTitle createdBy = validated (parseTitle rawTitle) $ \title -> do
    taskId <- tasks.nextId
    now <- tasks.clock
    let (task, event) = Domain.create NewTask{id = taskId, title, createdBy, now}
    tasks.repository.insert task (tasks.events.publish event)
    pure (Right task)

list :: Tasks -> IO [Task]
list tasks = tasks.repository.list

changeStatus :: Tasks -> Text -> TaskStatus -> Word32 -> IO (Either AppError Task)
changeStatus tasks rawId status expected = validated (parseTaskId rawId) $ \taskId ->
    tasks.repository.find taskId >>= \case
        Nothing -> pure (Left NotFound)
        Just current -> do
            now <- tasks.clock
            validated (Domain.changeStatus current status expected now) $ \case
                (same, Nothing) -> pure (Right same)
                (next, Just event) -> do
                    updated <- tasks.repository.update next expected (tasks.events.publish event)
                    if updated
                        then pure (Right next)
                        else overtaken <$> tasks.repository.find taskId
  where
    -- 다른 요청이나 같은 DB를 쓰는 다른 프로세스가 그 사이에 수정하거나 지웠습니다.
    overtaken = \case
        Nothing -> Left NotFound
        Just task -> Left (Domain VersionConflict{expected, actual = task.version})

delete :: Tasks -> Text -> IO (Either AppError ())
delete tasks rawId = validated (parseTaskId rawId) $ \taskId -> do
    deleted <- tasks.repository.delete taskId (tasks.events.publish (Domain.delete taskId))
    pure (if deleted then Right () else Left NotFound)

{-| 구독을 먼저 시작한 뒤 목록을 읽으므로 그 사이의 변경도 놓치지 않습니다. 대신
스냅샷에 이미 반영된 이벤트가 다시 올 수 있어, 받는 쪽은 버전으로 걸러냅니다.
-}
watch :: Tasks -> ([Task] -> STM (Either MissedEvents [TaskEvent]) -> IO a) -> IO a
watch tasks body = case tasks.events of
    EventBus{withSubscription} -> withSubscription $ \next -> do
        snapshot <- tasks.repository.list
        body snapshot next

validated :: Either DomainError a -> (a -> IO (Either AppError b)) -> IO (Either AppError b)
validated value next = either (pure . Left . Domain) next value
