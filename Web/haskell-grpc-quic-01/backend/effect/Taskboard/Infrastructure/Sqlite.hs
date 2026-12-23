-- | 작업과 세션의 SQLite 저장소.
module Taskboard.Infrastructure.Sqlite (Store (..), withStore, openStore) where

import Control.Concurrent.Async (async, wait)
import Control.Concurrent.MVar (MVar, newEmptyMVar, putMVar, takeMVar)
import Control.Concurrent.STM
import Control.Exception (Exception, SomeException, bracket, finally, onException, throwIO, try)
import Control.Monad (replicateM_, when)
import Data.Int (Int64)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Database.SQLite.Simple (Only (..), Query)
import Database.SQLite.Simple qualified as Sql
import Database.SQLite3 qualified as Direct
import Taskboard.Application.Ports
import Taskboard.Domain
import Taskboard.Kernel (statusName)

data Store = Store
    { tasks :: TaskRepository
    , sessions :: SessionRepository
    , close :: IO ()
    }

-- | 저장된 값이 도메인 규칙에 맞지 않습니다.
newtype CorruptRow = CorruptRow DomainError
    deriving stock (Show)

instance Exception CorruptRow

schema :: [Query]
schema =
    [ "CREATE TABLE IF NOT EXISTS tasks (\
      \ id TEXT PRIMARY KEY NOT NULL,\
      \ title TEXT NOT NULL,\
      \ status TEXT NOT NULL CHECK (status IN ('todo', 'doing', 'done')),\
      \ created_by TEXT NOT NULL,\
      \ created_at INTEGER NOT NULL,\
      \ updated_at INTEGER NOT NULL,\
      \ version INTEGER NOT NULL CHECK (version > 0)\
      \) STRICT"
    , "CREATE TABLE IF NOT EXISTS sessions (\
      \ id TEXT PRIMARY KEY NOT NULL,\
      \ common_name TEXT NOT NULL,\
      \ expires_at INTEGER NOT NULL\
      \) STRICT"
    , -- 로그인할 때마다 만료된 세션을, 로그아웃할 때 사용자의 세션을 찾습니다.
      "CREATE INDEX IF NOT EXISTS sessions_expires_at ON sessions (expires_at)"
    , "CREATE INDEX IF NOT EXISTS sessions_common_name ON sessions (common_name)"
    ]

withStore :: FilePath -> (Store -> IO a) -> IO a
withStore path = bracket (openStore path) (.close)

openStore :: FilePath -> IO Store
openStore path = do
    connection <- open
    flip onException (Sql.close connection) $ do
        mode <- Sql.query_ connection "PRAGMA journal_mode = WAL"
        mapM_ (Sql.execute_ connection) schema
        -- WAL에서는 읽기가 쓰기의 fsync를 기다리지 않습니다. WAL을 쓸 수 없으면(메모리 DB 등)
        -- 연결을 나눠도 이점이 없거나 다른 DB가 되므로 쓰기 연결을 함께 씁니다.
        readers <- if mode == [Only ("wal" :: Text)] then Just <$> openReaders open else pure Nothing
        (writing@(Writing write), closeWriter) <- startWriter connection
        let reading = maybe (Reading (\statement -> write statement (const (pure ())))) fst readers
        pure
            Store
                { tasks = taskRepository reading writing
                , sessions = sessionRepository reading writing
                , -- WAL을 정리하는 마지막 연결이 쓰기 연결이 되도록 읽기 연결부터 닫습니다.
                  close = mapM_ snd readers `finally` closeWriter
                }
  where
    open = do
        connection <- Sql.open path
        Sql.execute_ connection "PRAGMA busy_timeout = 5000" `onException` Sql.close connection
        pure connection

-- | SQL을 맡기고 결과를 받는 방법. 두 번째 인자는 저장이 확정된 뒤에 할 일입니다.
newtype Writing = Writing (forall a. (Sql.Connection -> IO a) -> (a -> IO ()) -> IO a)

data Job = forall a. Job (Sql.Connection -> IO a) (a -> IO ()) (MVar (Either SomeException a))

{-| 쓰기 연결을 혼자 쓰는 스레드와, 맡은 쓰기를 마치고 연결을 닫는 동작.

커밋마다 디스크 기록(fsync)을 기다려야 하므로, 앞선 커밋을 기다리는 동안 쌓인 쓰기를 트랜잭션
하나로 묶어 fsync를 나눠 씁니다. 호출자는 자기 쓰기가 확정된 뒤에 결과를 받습니다.
-}
startWriter :: Sql.Connection -> IO (Writing, IO ())
startWriter connection = do
    jobs <- newTQueueIO
    closed <- newTVarIO False
    let submit :: (Sql.Connection -> IO a) -> (a -> IO ()) -> IO a
        submit statement stored = do
            result <- newEmptyMVar
            atomically $ do
                late <- readTVar closed
                when late (throwSTM (userError "저장소가 닫혔습니다"))
                writeTQueue jobs (Job statement stored result)
            takeMVar result >>= either throwIO pure
        waiting = (:) <$> readTQueue jobs <*> flushTQueue jobs
        loop =
            atomically (waiting `orElse` ([] <$ (readTVar closed >>= check))) >>= \case
                [] -> pure ()
                batch -> commit connection batch >> loop
    writer <- async loop
    pure (Writing submit, atomically (writeTVar closed True) >> wait writer >> Sql.close connection)

-- | 묶음이 실패하면 되돌린 뒤 하나씩 다시 실행해, 잘못된 쓰기만 실패하게 합니다.
commit :: Sql.Connection -> [Job] -> IO ()
commit connection = \case
    [job] -> alone job
    batch ->
        try (transaction (traverse attempt batch)) >>= \case
            Right finished -> sequence_ finished
            Left (_ :: SomeException) -> mapM_ alone batch
  where
    transaction statements = do
        Sql.execute_ connection "BEGIN IMMEDIATE"
        (statements <* Sql.execute_ connection "COMMIT") `onException` rollback
    -- 심각한 오류에서는 SQLite가 이미 되돌렸을 수 있으므로 실패해도 괜찮습니다.
    rollback = try (Sql.execute_ connection "ROLLBACK") :: IO (Either SomeException ())
    attempt (Job statement stored result) = finish stored result <$> statement connection
    alone (Job statement stored result) = try (statement connection) >>= either (putMVar result . Left) (finish stored result)
    finish :: (a -> IO ()) -> MVar (Either SomeException a) -> a -> IO ()
    finish stored result value = try (stored value) >>= putMVar result . fmap (const value)

-- | 동시에 읽을 수 있는 연결의 수. 서버의 RTS 스레드 수(@-N4@)와 같습니다.
readerCount :: Int
readerCount = 4

-- | 읽기 전용 연결들과, 쓰던 읽기가 끝나기를 기다려 모두 닫는 동작.
openReaders :: IO Sql.Connection -> IO (Reading, IO ())
openReaders open = do
    idle <- newTQueueIO
    let acquire = atomically (readTQueue idle)
        release = atomically . writeTQueue idle
    flip onException (atomically (flushTQueue idle) >>= mapM_ Sql.close) . replicateM_ readerCount $ do
        connection <- open
        Sql.execute_ connection "PRAGMA query_only = ON" `onException` Sql.close connection
        release connection
    pure (Reading (bracket acquire release), replicateM_ readerCount (acquire >>= Sql.close))

-- | 읽을 연결을 빌려 쓰는 방법.
newtype Reading = Reading (forall a. (Sql.Connection -> IO a) -> IO a)

taskRepository :: Reading -> Writing -> TaskRepository
taskRepository (Reading reading) (Writing writing) =
    TaskRepository
        { list = reading (\c -> selectTasks c "ORDER BY created_at, id" [])
        , find = \key -> listToMaybe <$> reading (\c -> selectTasks c "WHERE id = ?" [Direct.SQLText (taskIdText key)])
        , insert = \task stored -> flip writing (const stored) $ \c ->
            Sql.execute
                c
                "INSERT INTO tasks (id, title, status, created_by, created_at, updated_at, version)\
                \ VALUES (?, ?, ?, ?, ?, ?, ?)"
                ( taskIdText task.id
                , titleText task.title
                , statusName task.status
                , task.createdBy
                , millis task.createdAt
                , millis task.updatedAt
                , fromIntegral task.version :: Int64
                )
        , update = \task expected stored ->
            changed stored $ \c ->
                Sql.execute
                    c
                    "UPDATE tasks SET title = ?, status = ?, updated_at = ?, version = ? WHERE id = ? AND version = ?"
                    ( titleText task.title
                    , statusName task.status
                    , millis task.updatedAt
                    , fromIntegral task.version :: Int64
                    , taskIdText task.id
                    , fromIntegral expected :: Int64
                    )
        , delete = \key stored ->
            changed stored $ \c -> Sql.execute c "DELETE FROM tasks WHERE id = ?" (Only (taskIdText key))
        }
  where
    changed stored statement = writing (\c -> statement c >> (== 1) <$> Sql.changes c) (`when` stored)

millis :: Timestamp -> Int64
millis (Timestamp value) = value

{-| 목록은 행이 많을 수 있어, 행마다 튜플과 파서를 거치는 sqlite-simple 대신 열을 바로 읽습니다.
열의 형식은 @STRICT@ 테이블이 보장합니다.
-}
selectTasks :: Sql.Connection -> Text -> [Direct.SQLData] -> IO [Task]
selectTasks connection rest parameters =
    bracket (Direct.prepare (Sql.connectionHandle connection) (columns <> rest)) Direct.finalize $ \statement -> do
        Direct.bind statement parameters
        let loop tasks =
                Direct.step statement >>= \case
                    Direct.Done -> pure (reverse tasks)
                    Direct.Row -> readTask statement >>= loop . (: tasks)
        loop []
  where
    columns = "SELECT id, title, status, created_by, created_at, updated_at, version FROM tasks "

-- | DB에서 읽은 값도 도메인 검증을 다시 거칩니다.
readTask :: Direct.Statement -> IO Task
readTask statement = do
    rawId <- Direct.columnText statement 0
    rawTitle <- Direct.columnText statement 1
    rawStatus <- Direct.columnText statement 2
    createdBy <- Direct.columnText statement 3
    created <- Direct.columnInt64 statement 4
    updated <- Direct.columnInt64 statement 5
    version <- Direct.columnInt64 statement 6
    either (throwIO . CorruptRow) pure $ do
        taskId <- parseTaskId rawId
        title <- parseTitle rawTitle
        status <- parseStatus rawStatus
        pure
            Task
                { id = taskId
                , title
                , status
                , createdBy
                , createdAt = Timestamp created
                , updatedAt = Timestamp updated
                , version = fromIntegral version
                }

sessionRepository :: Reading -> Writing -> SessionRepository
sessionRepository (Reading reading) (Writing write) =
    SessionRepository
        { insert = \key session -> writing $ \c ->
            Sql.execute
                c
                "INSERT INTO sessions (id, common_name, expires_at) VALUES (?, ?, ?)"
                (sessionIdText key, session.commonName, millis session.expiresAt)
        , find = \key -> do
            rows <- reading $ \c ->
                Sql.query c "SELECT common_name, expires_at FROM sessions WHERE id = ?" (Only (sessionIdText key))
            pure (toSession <$> listToMaybe rows)
        , deleteAllOf = \name -> writing $ \c -> Sql.execute c "DELETE FROM sessions WHERE common_name = ?" (Only name)
        , deleteExpired = \now -> writing $ \c -> Sql.execute c "DELETE FROM sessions WHERE expires_at <= ?" (Only (millis now))
        }
  where
    writing statement = write statement (const (pure ()))
    toSession (commonName, expires) = Session{commonName, expiresAt = Timestamp expires}
