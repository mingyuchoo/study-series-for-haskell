module InfrastructureSpec (spec) where

import Control.Concurrent.STM
import Control.Monad (replicateM_)
import Data.ByteString qualified as B
import Data.Either (fromRight)
import Data.IORef
import Data.Text qualified as T
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Taskboard.Application.Ports
import Taskboard.Application.Sessions
import Taskboard.Domain
import Taskboard.Infrastructure.EventBus
import Taskboard.Infrastructure.Sqlite
import Taskboard.Infrastructure.System
import Test.Hspec

task :: Task
task = either (error . show) id $ do
    key <- parseTaskId "t-1"
    title <- parseTitle "'; DROP TABLE tasks; --"
    pure (fst (create NewTask{id = key, title, createdBy = "alice", now = Timestamp 1}))

spec :: Spec
spec = do
    it "다시 열어도 남아 있고, 버전이 맞을 때만 갱신한다" . withDatabase $ \path -> do
        withStore path (\store -> store.tasks.insert task)
        withStore path $ \Store{tasks = repository} -> do
            repository.list `shouldReturn` [task]
            let (next, _) = fromRight (error "전이 실패") (changeStatus task Done 1 (Timestamp 2))
            repository.update next 9 `shouldReturn` False
            repository.update next 1 `shouldReturn` True
            repository.find task.id `shouldReturn` Just next
            repository.delete task.id `shouldReturn` True
            repository.delete task.id `shouldReturn` False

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
            atomically fresh `shouldReturn` Right (Deleted task.id)

    it "UUIDv7 형식을 지킨다" $
        uuidV7 (Timestamp 0x0123456789AB) (B.replicate 10 0xFF) `shouldBe` T.pack "01234567-89ab-7fff-bfff-ffffffffffff"
  where
    withDatabase body = withSystemTempDirectory "taskboard" (body . (</> "test.sqlite"))
