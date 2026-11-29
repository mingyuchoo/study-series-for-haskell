{-# LANGUAGE DeriveGeneric     #-}
{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards   #-}

module Domain.Repositories.Entities.Todo
  ( NewTodo (..)
  , Priority (..)
  , Status (TodoStatus, DoingStatus, DoneStatus)
  , Todo (..)
  , ValidationError (..)
  , mkNewTodo
  , mkTodo
  , validateTodoTitle
  ) where


import Data.Aeson (FromJSON (..), ToJSON (..), Value (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime)

import Database.SQLite.Simple (FromRow (..), ToRow (..), field)
import Database.SQLite.Simple.Internal (RowParser)

import Flow ((<|))

import GHC.Generics (Generic)


data Priority = Low | Medium | High
  deriving (Bounded, Eq, Generic, Read)

instance Enum Priority where
  fromEnum Low    = 0
  fromEnum Medium = 1
  fromEnum High   = 2

  toEnum n = case n `mod` 3 of
    0 -> Low
    1 -> Medium
    2 -> High
    _ -> error "Impossible case in Priority toEnum"

  succ High   = Low
  succ Medium = High
  succ Low    = Medium

  pred Low    = High
  pred High   = Medium
  pred Medium = Low

instance Show Priority where
  show Low    = "Low"
  show Medium = "Medium"
  show High   = "High"

instance FromJSON Priority where
  parseJSON (String t) = case T.unpack t of
    "Low"    -> pure Low
    "Medium" -> pure Medium
    "High"   -> pure High
    _        -> fail <| "Unknown priority: " ++ T.unpack t
  parseJSON _ = fail "Expected String for Priority"

instance ToJSON Priority where
  toJSON Low    = String "Low"
  toJSON Medium = String "Medium"
  toJSON High   = String "High"

data Status = TodoStatus | DoingStatus | DoneStatus
  deriving (Bounded, Eq, Generic, Read)

instance Enum Status where
  fromEnum TodoStatus  = 0
  fromEnum DoingStatus = 1
  fromEnum DoneStatus  = 2

  toEnum n = case n `mod` 3 of
    0 -> TodoStatus
    1 -> DoingStatus
    2 -> DoneStatus
    _ -> error "Impossible case in Status toEnum"

  succ DoneStatus  = TodoStatus
  succ DoingStatus = DoneStatus
  succ TodoStatus  = DoingStatus

  pred TodoStatus  = DoneStatus
  pred DoneStatus  = DoingStatus
  pred DoingStatus = TodoStatus

instance Show Status where
  show TodoStatus  = "Todo"
  show DoingStatus = "Doing"
  show DoneStatus  = "Done"

instance FromJSON Status where
  parseJSON (String t) = case T.unpack t of
    "TodoStatus"  -> pure TodoStatus
    "DoingStatus" -> pure DoingStatus
    "DoneStatus"  -> pure DoneStatus
    _             -> fail <| "Unknown status: " ++ T.unpack t
  parseJSON _ = fail "Expected String for Status"

instance ToJSON Status where
  toJSON TodoStatus  = String "Todo"
  toJSON DoingStatus = String "Doing"
  toJSON DoneStatus  = String "Done"

data Todo = Todo
  { todoId    :: !Int
  , todoTitle :: !Text
  , createdAt :: !UTCTime
  , priority  :: !Priority
  , status    :: !Status
  }
  deriving (Eq, Generic, Show)

mkTodo :: Int -> Text -> UTCTime -> Priority -> Status -> Todo
mkTodo todoId' title time prio stat =
  Todo
    { todoId = todoId'
    , todoTitle = title
    , createdAt = time
    , priority = prio
    , status = stat
    }

data NewTodo = NewTodo
  { newTodoTitle    :: Text
  , newTodoPriority :: Priority
  }
  deriving (Eq, Generic, Show)

mkNewTodo :: Text -> NewTodo
mkNewTodo title = NewTodo title Medium

newtype ValidationError = ValidationError { errorMessage :: Text }
  deriving (Eq, Generic, Show)

instance FromJSON Todo

instance ToJSON Todo

instance FromJSON NewTodo
instance ToJSON NewTodo

instance ToJSON ValidationError
instance FromJSON ValidationError

instance FromRow Todo where
  fromRow = do
    tId <- field
    tTitle <- field
    tCreatedAt <- field
    tPriorityStr <- field :: RowParser String
    tStatusStr <- field :: RowParser String
    let tPriority = case tPriorityStr of
          "Low"    -> Low
          "Medium" -> Medium
          "High"   -> High
          _        -> Medium
    let tStatus = case tStatusStr of
          "Done"  -> DoneStatus
          "Doing" -> DoingStatus
          _       -> TodoStatus
    pure <| Todo tId tTitle tCreatedAt tPriority tStatus

instance ToRow Todo where
  toRow Todo {..} = toRow (todoId, todoTitle, createdAt, show priority, show status)

validateTodoTitle :: Text -> Either ValidationError ()
validateTodoTitle title
  | T.null title = Left <| ValidationError "TodoTitle cannot be empty"
  | T.length title < 3 =
      Left <| ValidationError "TodoTitle must be at least 3 characters long"
  | T.length title > 50 =
      Left <| ValidationError "TodoTitle must be at most 50 characters long"
  | otherwise = Right ()
