{-# LANGUAGE DerivingStrategies         #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE OverloadedStrings          #-}

module Todo.Store.Sqlite
  ( SqliteT
  , StoreError (..)
  , closeStore
  , openStore
  , runSqlite
  , withStore
  ) where

import Control.Exception (Exception, throwIO)
import Control.Monad.IO.Class (MonadIO (..))
import Control.Monad.Reader (ReaderT (..), ask)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (Day, UTCTime, getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601ParseM, iso8601Show)
import Database.SQLite.Simple
  ( Connection
  , FromRow (..)
  , Only (..)
  , Query (..)
  , changes
  , close
  , execute
  , executeMany
  , field
  , lastInsertRowId
  , open
  , query
  , query_
  , withTransaction
  )
import Todo.Core.Repository (NewTodo (..), TodoRepository (..))
import Todo.Core.Types
  ( ListId (..)
  , Priority
  , Status (..)
  , Tag (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  , priorityFromName
  , priorityName
  , statusFromName
  , statusName
  )
import Todo.Store.Migration (applySchema, configureConnection, withBusyRetry)

newtype StoreError = CorruptedRow Text
  deriving stock (Eq, Show)

instance Exception StoreError

newtype SqliteT m a = SqliteT (ReaderT Connection m a)
  deriving newtype (Functor, Applicative, Monad, MonadIO)

runSqlite :: Connection -> SqliteT m a -> m a
runSqlite conn (SqliteT action) = runReaderT action conn

openStore :: FilePath -> IO Connection
openStore path = do
  conn <- open path
  now <- getCurrentTime
  withBusyRetry $ do
    configureConnection conn
    applySchema conn now
  pure conn

closeStore :: Connection -> IO ()
closeStore = close

withStore :: FilePath -> (Connection -> IO a) -> IO a
withStore path action = do
  conn <- openStore path
  result <- action conn
  closeStore conn
  pure result


data TodoRow = TodoRow
  { rowId        :: Int
  , rowTitle     :: Text
  , rowListId    :: Text
  , rowStatus    :: Text
  , rowPriority  :: Text
  , rowDueOn     :: Maybe Text
  , rowCreatedAt :: Text
  , rowUpdatedAt :: Text
  }

instance FromRow TodoRow where
  fromRow =
    TodoRow
      <$> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field

selectColumns :: Text
selectColumns = "id, title, list_id, status, priority, due_on, created_at, updated_at"


decodeStatus :: Int -> Text -> IO Status
decodeStatus tid raw = case statusFromName raw of
  Just status -> pure status
  Nothing     -> throwIO (CorruptedRow (rowLabel tid <> "알 수 없는 상태: " <> raw))

decodePriority :: Int -> Text -> IO Priority
decodePriority tid raw = case priorityFromName raw of
  Just priority -> pure priority
  Nothing       -> throwIO (CorruptedRow (rowLabel tid <> "알 수 없는 우선순위: " <> raw))

decodeDay :: Int -> Text -> IO Day
decodeDay tid raw = case iso8601ParseM (T.unpack raw) of
  Just day -> pure day
  Nothing  -> throwIO (CorruptedRow (rowLabel tid <> "날짜 형식 오류: " <> raw))

decodeTime :: Int -> Text -> IO UTCTime
decodeTime tid raw = case iso8601ParseM (T.unpack raw) of
  Just time -> pure time
  Nothing   -> throwIO (CorruptedRow (rowLabel tid <> "시각 형식 오류: " <> raw))

rowLabel :: Int -> Text
rowLabel tid = "todos.id=" <> T.pack (show tid) <> ": "

toTodo :: Set Tag -> TodoRow -> IO Todo
toTodo tags row = do
  let tid = rowId row
  status <- decodeStatus tid (rowStatus row)
  priority <- decodePriority tid (rowPriority row)
  dueOn <- traverse (decodeDay tid) (rowDueOn row)
  createdAt <- decodeTime tid (rowCreatedAt row)
  updatedAt <- decodeTime tid (rowUpdatedAt row)
  pure
    Todo
      { todoId = TodoId tid
      , todoTitle = Title (rowTitle row)
      , todoListId = ListId (rowListId row)
      , todoStatus = status
      , todoPriority = priority
      , todoTags = tags
      , todoDueOn = dueOn
      , todoCreatedAt = createdAt
      , todoUpdatedAt = updatedAt
      }

encodeDay :: Day -> Text
encodeDay = T.pack . iso8601Show

encodeTime :: UTCTime -> Text
encodeTime = T.pack . iso8601Show


tagsFor :: Connection -> Int -> IO (Set Tag)
tagsFor conn tid = do
  rows <- query conn "SELECT tag FROM todo_tags WHERE todo_id = ?" (Only tid)
  pure (Set.fromList [Tag t | Only t <- rows])

allTagsByTodo :: Connection -> IO (Map Int (Set Tag))
allTagsByTodo conn = do
  rows <- query_ conn "SELECT todo_id, tag FROM todo_tags"
  pure (Map.fromListWith Set.union [(tid, Set.singleton (Tag t)) | (tid, t) <- rows])

writeTags :: Connection -> Int -> Set Tag -> IO ()
writeTags conn tid tags = do
  execute conn "DELETE FROM todo_tags WHERE todo_id = ?" (Only tid)
  executeMany
    conn
    "INSERT INTO todo_tags (todo_id, tag) VALUES (?, ?)"
    [(tid, unTag tag) | tag <- Set.toList tags]


withConnection :: (MonadIO m) => (Connection -> IO a) -> SqliteT m a
withConnection action = SqliteT $ do
  conn <- ask
  liftIO (action conn)

instance (MonadIO m) => TodoRepository (SqliteT m) where
  insertTodo new = withConnection $ \conn -> withTransaction conn $ do
    execute
      conn
      "INSERT INTO todos (title, list_id, status, priority, due_on, created_at, updated_at)\
      \ VALUES (?, ?, ?, ?, ?, ?, ?)"
      ( unTitle (newTitle new)
      , unListId (newListId new)
      , statusName Pending
      , priorityName (newPriority new)
      , encodeDay <$> newDueOn new
      , encodeTime (newCreatedAt new)
      , encodeTime (newCreatedAt new)
      )
    rowid <- lastInsertRowId conn
    let tid = fromIntegral (rowid :: Int64)
    writeTags conn tid (newTags new)
    pure
      Todo
        { todoId = TodoId tid
        , todoTitle = newTitle new
        , todoListId = newListId new
        , todoStatus = Pending
        , todoPriority = newPriority new
        , todoTags = newTags new
        , todoDueOn = newDueOn new
        , todoCreatedAt = newCreatedAt new
        , todoUpdatedAt = newCreatedAt new
        }

  findTodo (TodoId tid) = withConnection $ \conn -> do
    rows <- query conn (selectFrom "WHERE id = ?") (Only tid)
    case rows of
      [] -> pure Nothing
      row : _ -> do
        tags <- tagsFor conn tid
        Just <$> toTodo tags row

  allTodos = withConnection $ \conn -> do
    rows <- query_ conn (selectFrom "ORDER BY id")
    tagMap <- allTagsByTodo conn
    mapM (\row -> toTodo (Map.findWithDefault Set.empty (rowId row) tagMap) row) rows

  replaceTodo todo = withConnection $ \conn -> withTransaction conn $ do
    let TodoId tid = todoId todo
    execute
      conn
      "UPDATE todos SET title = ?, list_id = ?, status = ?, priority = ?,\
      \ due_on = ?, updated_at = ? WHERE id = ?"
      ( unTitle (todoTitle todo)
      , unListId (todoListId todo)
      , statusName (todoStatus todo)
      , priorityName (todoPriority todo)
      , encodeDay <$> todoDueOn todo
      , encodeTime (todoUpdatedAt todo)
      , tid
      )
    affected <- changes conn
    if affected == 0
      then pure False
      else do
        writeTags conn tid (todoTags todo)
        pure True

  removeTodo (TodoId tid) = withConnection $ \conn -> withTransaction conn $ do
    execute conn "DELETE FROM todos WHERE id = ?" (Only tid)
    affected <- changes conn
    pure (affected > 0)

selectFrom :: Text -> Query
selectFrom rest = Query ("SELECT " <> selectColumns <> " FROM todos " <> rest)
