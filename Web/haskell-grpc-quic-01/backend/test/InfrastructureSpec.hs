module InfrastructureSpec (spec) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (forConcurrently, poll, wait, withAsync)
import Control.Concurrent.STM
import Control.Exception (SomeException, try)
import Control.Monad (replicateM_)
import Data.ByteString qualified as B
import Data.Either (fromRight, isLeft)
import Data.IORef
import Data.Maybe (isNothing)
import Data.Text qualified as T
import Database.SQLite.Simple qualified as Sql
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Timeout (timeout)
import Taskboard.Application.Ports
import Taskboard.Application.Sessions
import Taskboard.Domain
import Taskboard.Infrastructure.EventBus
import Taskboard.Infrastructure.Sqlite
import Taskboard.Infrastructure.System
import Test.Hspec

task :: Task
task = taskNamed "t-1"

taskNamed :: T.Text -> Task
taskNamed name = either (error . show) id $ do
    key <- parseTaskId name
    title <- parseTitle "'; DROP TABLE tasks; --"
    pure (fst (create NewTask{id = key, title, createdBy = "alice", now = Timestamp 1}))

-- | 저장한 뒤에 할 일이 없습니다.
nothing :: IO ()
nothing = pure ()

spec :: Spec
spec = do
    it "다시 열어도 남아 있고, 버전이 맞을 때만 갱신한다" . withDatabase $ \path -> do
        withStore path (\store -> store.tasks.insert task nothing)
        withStore path $ \Store{tasks = repository} -> do
            repository.list `shouldReturn` [task]
            let (next, _) = fromRight (error "전이 실패") (changeStatus task Done 1 (Timestamp 2))
            repository.update next 9 nothing `shouldReturn` False
            repository.update next 1 nothing `shouldReturn` True
            repository.find task.id `shouldReturn` Just next
            repository.delete task.id nothing `shouldReturn` True
            repository.delete task.id nothing `shouldReturn` False

    it "쓰기가 진행 중이어도 읽기는 기다리지 않는다" . withDatabase $ \path -> withStore path $ \store -> do
        store.tasks.insert task nothing
        -- 다른 연결이 쓰기 잠금을 쥐면 저장소의 쓰기도 그 잠금을 기다리며 멈춥니다.
        Sql.withConnection path $ \other -> do
            Sql.execute_ other "BEGIN IMMEDIATE"
            withAsync (store.tasks.delete task.id nothing) $ \writer -> do
                threadDelay 100_000
                timeout 1_000_000 store.tasks.list `shouldReturn` Just [task]
                isNothing <$> poll writer `shouldReturn` True
                Sql.execute_ other "COMMIT"
                wait writer `shouldReturn` True
        store.tasks.list `shouldReturn` []

    it "겹친 쓰기는 잘못된 것만 실패하고, 저장한 순서대로 알린다" . withDatabase $ \path -> withStore path $ \store -> do
        store.tasks.insert task nothing
        stored <- newIORef []
        let record key = modifyIORef stored (key :)
            -- 하나는 이미 있는 ID라서 같은 묶음의 다른 쓰기까지 되돌리게 합니다.
            new = [taskNamed ("n-" <> T.pack (show n)) | n <- [1 :: Int .. 50]]
            insert each = try (store.tasks.insert each (record each.id)) :: IO (Either SomeException ())
        results <- Sql.withConnection path $ \other -> do
            Sql.execute_ other "BEGIN IMMEDIATE"
            withAsync (forConcurrently (task : new) insert) $ \writers -> do
                -- 첫 쓰기가 잠금을 기다리는 동안 나머지가 쌓여 한 묶음이 됩니다.
                threadDelay 100_000
                readIORef stored `shouldReturn` []
                Sql.execute_ other "COMMIT"
                wait writers
        map isLeft results `shouldBe` (True : map (const False) new)
        saved <- Sql.withConnection path $ \other -> Sql.query_ other "SELECT id FROM tasks WHERE id <> 't-1' ORDER BY rowid"
        map taskIdText . reverse <$> readIORef stored `shouldReturn` map Sql.fromOnly saved
        length saved `shouldBe` 50

    it "WAL을 쓸 수 없는 메모리 DB에서도 쓴 것을 읽는다" . withStore ":memory:" $ \store -> do
        store.tasks.insert task nothing
        store.tasks.list `shouldReturn` [task]

    it "세션은 만료되고, 사용자 단위로 끝낼 수 있다" . withDatabase $ \path -> withStore path $ \store -> do
        now <- newIORef (Timestamp 0)
        let sessions = Sessions{repository = store.sessions, nextToken = randomTokens, clock = readIORef now}
            active token = fmap (.commonName) <$> findActive sessions (sessionId token)
        first <- signIn sessions "alice"
        second <- signIn sessions "alice"
        other <- signIn sessions "bob"
        first `shouldNotBe` second
        active first `shouldReturn` Just "alice"
        signOut sessions "alice"
        active first `shouldReturn` Nothing
        active second `shouldReturn` Nothing
        active other `shouldReturn` Just "bob"
        writeIORef now (Timestamp 900_000)
        active other `shouldReturn` Nothing

    it "느린 구독자만 놓침을 통보받고, 발행은 멈추지 않는다" $ do
        bus <- newBroadcastBus 2
        let EventBus{withSubscription} = bus
        withSubscription $ \slow -> do
            replicateM_ 5 (bus.publish (Created task))
            atomically slow `shouldReturn` Left MissedEvents
        withSubscription $ \fresh -> do
            bus.publish (Deleted task.id)
            atomically fresh `shouldReturn` Right [Deleted task.id]
            bus.publish (Created task)
            bus.publish (Deleted task.id)
            atomically fresh `shouldReturn` Right [Created task, Deleted task.id]

    it "UUIDv7 형식을 지킨다" $
        uuidV7 (Timestamp 0x0123456789AB) (B.replicate 10 0xFF) `shouldBe` T.pack "01234567-89ab-7fff-bfff-ffffffffffff"
  where
    withDatabase body = withSystemTempDirectory "taskboard" (body . (</> "test.sqlite"))
