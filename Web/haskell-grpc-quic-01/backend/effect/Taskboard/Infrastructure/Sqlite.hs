-- | 작업과 세션의 SQLite 저장소.
module Taskboard.Infrastructure.Sqlite (Store (..), withStore, openStore) where

import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Exception (Exception, bracket, onException, throwIO)
import Control.Monad (void)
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
    connection <- Sql.open path
    flip onException (Sql.close connection) $ do
        Sql.execute_ connection "PRAGMA busy_timeout = 5000"
        void (Sql.query_ connection "PRAGMA journal_mode = WAL" :: IO [Only Text])
        mapM_ (Sql.execute_ connection) schema
    -- changes()가 다른 스레드의 쓰기와 섞이지 않도록 연결 하나를 차례로 씁니다.
    lock <- newMVar connection
    let use = withMVar lock
    pure
        Store
            { tasks = taskRepository use
            , sessions = sessionRepository use
            , close = use Sql.close
            }

type Use = forall a. (Sql.Connection -> IO a) -> IO a

type TaskRow = (Text, Text, Text, Text, Int64, Int64, Int64)

taskRepository :: Use -> TaskRepository
taskRepository use =
    TaskRepository
        { list = use (\c -> Sql.query_ c (columns <> " ORDER BY created_at, id")) >>= traverse toTask
        , find = \key -> do
            rows <- use $ \c -> Sql.query c (columns <> " WHERE id = ?") (Only (taskIdText key))
            traverse toTask (listToMaybe rows)
        , insert = \task -> use $ \c ->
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
            changed use $ \c ->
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
            changed use $ \c -> Sql.execute c "DELETE FROM tasks WHERE id = ?" (Only (taskIdText key))
        }
  where
    columns = "SELECT id, title, status, created_by, created_at, updated_at, version FROM tasks"

changed :: Use -> (Sql.Connection -> IO ()) -> IO Bool
changed use statement = use $ \c -> statement c >> (== 1) <$> Sql.changes c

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

sessionRepository :: Use -> SessionRepository
sessionRepository use =
    SessionRepository
        { insert = \key session -> use $ \c ->
            Sql.execute
                c
                "INSERT INTO sessions (id, common_name, expires_at) VALUES (?, ?, ?)"
                (sessionIdText key, session.commonName, millis session.expiresAt)
        , find = \key -> do
            rows <- use $ \c ->
                Sql.query c "SELECT common_name, expires_at FROM sessions WHERE id = ?" (Only (sessionIdText key))
            pure (toSession <$> listToMaybe rows)
        , deleteAllOf = \name -> use $ \c -> Sql.execute c "DELETE FROM sessions WHERE common_name = ?" (Only name)
        , deleteExpired = \now -> use $ \c -> Sql.execute c "DELETE FROM sessions WHERE expires_at <= ?" (Only (millis now))
        }
  where
    toSession (commonName, expires) = Session{commonName, expiresAt = Timestamp expires}
