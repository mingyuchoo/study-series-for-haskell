-- | 작업과 세션의 SQLite 저장소.
module Taskboard.Infrastructure.Sqlite (Store (..), withStore, openStore) where

import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Concurrent.STM (atomically, flushTQueue, newTQueueIO, readTQueue, writeTQueue)
import Control.Exception (Exception, bracket, finally, onException, throwIO)
import Control.Monad (replicateM_)
import Data.Int (Int64)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Database.SQLite.Simple (Only (..), Query)
import Database.SQLite.Simple qualified as Sql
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
    ]

withStore :: FilePath -> (Store -> IO a) -> IO a
withStore path = bracket (openStore path) (.close)

openStore :: FilePath -> IO Store
openStore path = do
    connection <- open
    flip onException (Sql.close connection) $ do
        mode <- Sql.query_ connection "PRAGMA journal_mode = WAL"
        mapM_ (Sql.execute_ connection) schema
        -- changes()가 다른 스레드의 쓰기와 섞이지 않도록 쓰기는 연결 하나를 차례로 씁니다.
        lock <- newMVar connection
        let write = Use (withMVar lock)
        -- WAL에서는 읽기가 쓰기의 fsync를 기다리지 않습니다. WAL을 쓸 수 없으면(메모리 DB 등)
        -- 연결을 나눠도 이점이 없거나 다른 DB가 되므로 쓰기 연결을 함께 씁니다.
        (reading, closeReaders) <- if mode == [Only ("wal" :: Text)] then openReaders open else pure (write, pure ())
        pure
            Store
                { tasks = taskRepository reading write
                , sessions = sessionRepository reading write
                , -- WAL을 정리하는 마지막 연결이 쓰기 연결이 되도록 읽기 연결부터 닫습니다.
                  close = closeReaders `finally` withMVar lock Sql.close
                }
  where
    open = do
        connection <- Sql.open path
        Sql.execute_ connection "PRAGMA busy_timeout = 5000" `onException` Sql.close connection
        pure connection

-- | 동시에 읽을 수 있는 연결의 수. 서버의 RTS 스레드 수(@-N4@)와 같습니다.
readerCount :: Int
readerCount = 4

-- | 읽기 전용 연결들과, 쓰던 읽기가 끝나기를 기다려 모두 닫는 동작.
openReaders :: IO Sql.Connection -> IO (Use, IO ())
openReaders open = do
    idle <- newTQueueIO
    let acquire = atomically (readTQueue idle)
        release = atomically . writeTQueue idle
    flip onException (atomically (flushTQueue idle) >>= mapM_ Sql.close) . replicateM_ readerCount $ do
        connection <- open
        Sql.execute_ connection "PRAGMA query_only = ON" `onException` Sql.close connection
        release connection
    pure (Use (bracket acquire release), replicateM_ readerCount (acquire >>= Sql.close))

-- | 연결을 빌려 쓰는 방법.
newtype Use = Use (forall a. (Sql.Connection -> IO a) -> IO a)

type TaskRow = (Text, Text, Text, Text, Int64, Int64, Int64)

taskRepository :: Use -> Use -> TaskRepository
taskRepository (Use reading) (Use writing) =
    TaskRepository
        { list = reading (\c -> Sql.query_ c (columns <> " ORDER BY created_at, id")) >>= traverse toTask
        , find = \key -> do
            rows <- reading $ \c -> Sql.query c (columns <> " WHERE id = ?") (Only (taskIdText key))
            traverse toTask (listToMaybe rows)
        , insert = \task -> writing $ \c ->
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
        , update = \task expected ->
            changed $ \c ->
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
        , delete = \key ->
            changed $ \c -> Sql.execute c "DELETE FROM tasks WHERE id = ?" (Only (taskIdText key))
        }
  where
    columns = "SELECT id, title, status, created_by, created_at, updated_at, version FROM tasks"
    changed statement = writing $ \c -> statement c >> (== 1) <$> Sql.changes c

millis :: Timestamp -> Int64
millis (Timestamp value) = value

-- | DB에서 읽은 값도 도메인 검증을 다시 거칩니다.
toTask :: TaskRow -> IO Task
toTask (rawId, rawTitle, rawStatus, createdBy, created, updated, version) =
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

sessionRepository :: Use -> Use -> SessionRepository
sessionRepository (Use reading) (Use writing) =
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
    toSession (commonName, expires) = Session{commonName, expiresAt = Timestamp expires}
