{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE LambdaCase         #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Core.Types
  ( ListId (..)
  , Priority (..)
  , Status (..)
  , Tag (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  , defaultListId
  , priorityFromName
  , priorityName
  , statusFromName
  , statusName
  ) where

import Data.Set (Set)
import Data.Text (Text)
import Data.Time (Day, UTCTime)

newtype TodoId = TodoId { unTodoId :: Int }
  deriving stock (Eq, Ord, Show)

newtype ListId = ListId { unListId :: Text }
  deriving stock (Eq, Ord, Show)

defaultListId :: ListId
defaultListId = ListId "inbox"

newtype Title = Title { unTitle :: Text }
  deriving stock (Eq, Ord, Show)

newtype Tag = Tag { unTag :: Text }
  deriving stock (Eq, Ord, Show)

data Status = Pending | InProgress | Done | Archived
  deriving stock (Eq, Ord, Show, Enum, Bounded)

data Priority = Low | Normal | High | Urgent
  deriving stock (Eq, Ord, Show, Enum, Bounded)

statusName :: Status -> Text
statusName = \case
  Pending -> "pending"
  InProgress -> "in_progress"
  Done -> "done"
  Archived -> "archived"

statusFromName :: Text -> Maybe Status
statusFromName name =
  lookup name [(statusName s, s) | s <- [minBound .. maxBound]]

priorityName :: Priority -> Text
priorityName = \case
  Low -> "low"
  Normal -> "normal"
  High -> "high"
  Urgent -> "urgent"

priorityFromName :: Text -> Maybe Priority
priorityFromName name =
  lookup name [(priorityName p, p) | p <- [minBound .. maxBound]]

data Todo = Todo
  { todoId        :: TodoId
  , todoTitle     :: Title
  , todoListId    :: ListId
  , todoStatus    :: Status
  , todoPriority  :: Priority
  , todoTags      :: Set Tag
  , todoDueOn     :: Maybe Day
  , todoCreatedAt :: UTCTime
  , todoUpdatedAt :: UTCTime
  }
  deriving stock (Eq, Show)
