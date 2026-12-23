module ApplicationSpec (spec) where

import Control.Concurrent.STM
import Data.IORef
import Data.List (find)
import Taskboard.Application.Ports
import Taskboard.Application.Tasks (AppError (..), Tasks, newTasks)
import Taskboard.Application.Tasks qualified as Tasks
import Taskboard.Domain
import Test.Hspec hiding (before)

-- | 메모리 저장소와, 발행된 이벤트의 기록.
setup :: IO (Tasks, IORef [Task], IO [TaskEvent])
setup = do
    stored <- newIORef []
    published <- newIORef []
    let repository =
            TaskRepository
                { list = readIORef stored
                , find = \key -> find ((== key) . (.id)) <$> readIORef stored
                , insert = \task -> modifyIORef stored (<> [task])
                , update = \task expected -> do
                    let matches old = old.id == task.id && old.version == expected
                    before <- readIORef stored
                    writeIORef stored [if matches old then task else old | old <- before]
                    pure (any matches before)
                , delete = \key -> do
                    before <- readIORef stored
                    writeIORef stored (filter ((/= key) . (.id)) before)
                    pure (any ((== key) . (.id)) before)
                }
        bus = EventBus{publish = \event -> modifyIORef published (<> [event]), withSubscription = \body -> body retry}
    tasks <- newTasks repository bus (pure (Timestamp 42)) (either (fail . show) pure (parseTaskId "fixed"))
    pure (tasks, stored, readIORef published)

spec :: Spec
spec = do
    it "저장한 순서대로 발행한다" $ do
        (tasks, _, events) <- setup
        created <- Tasks.create tasks "hello" "alice" >>= either (fail . show) pure
        updated <- Tasks.changeStatus tasks "fixed" Done 1 >>= either (fail . show) pure
        Tasks.delete tasks "fixed" `shouldReturn` Right ()
        events `shouldReturn` [Created created, Updated updated, Deleted created.id]

    it "실패하거나 바뀐 것이 없으면 발행하지 않는다" $ do
        (tasks, _, events) <- setup
        Tasks.create tasks " " "alice" `shouldReturn` Left (Domain EmptyTitle)
        Tasks.changeStatus tasks "fixed" Done 1 `shouldReturn` Left NotFound
        Tasks.delete tasks "fixed" `shouldReturn` Left NotFound
        Tasks.delete tasks "../x" `shouldReturn` Left (Domain InvalidId)
        events `shouldReturn` []
        _ <- Tasks.create tasks "hello" "alice"
        _ <- Tasks.changeStatus tasks "fixed" Todo 1
        Tasks.changeStatus tasks "fixed" Done 9 `shouldReturn` Left (Domain VersionConflict{expected = 9, actual = 1})
        length <$> events `shouldReturn` 1
