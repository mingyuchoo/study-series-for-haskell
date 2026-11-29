{-# LANGUAGE DerivingStrategies #-}

module Todo.Core.Repository
  ( NewTodo (..)
  , TodoPatch (..)
  , TodoRepository (..)
  , emptyPatch
  ) where

import Data.Set (Set)
import Data.Time (Day, UTCTime)
import Todo.Core.Types (ListId, Priority, Tag, Title, Todo, TodoId)

data NewTodo = NewTodo
  { newTitle     :: Title
  , newListId    :: ListId
  , newPriority  :: Priority
  , newTags      :: Set Tag
  , newDueOn     :: Maybe Day
  , newCreatedAt :: UTCTime
  }
  deriving stock (Eq, Show)

data TodoPatch = TodoPatch
  { patchTitle    :: Maybe Title
  , patchListId   :: Maybe ListId
  , patchPriority :: Maybe Priority
  , patchTags     :: Maybe (Set Tag)
  , patchDueOn    :: Maybe (Maybe Day)
  }
  deriving stock (Eq, Show)

emptyPatch :: TodoPatch
emptyPatch =
  TodoPatch
    { patchTitle = Nothing
    , patchListId = Nothing
    , patchPriority = Nothing
    , patchTags = Nothing
    , patchDueOn = Nothing
    }

class (Monad m) => TodoRepository m where
  insertTodo :: NewTodo -> m Todo
  findTodo :: TodoId -> m (Maybe Todo)
  allTodos :: m [Todo]
  replaceTodo :: Todo -> m Bool
  removeTodo :: TodoId -> m Bool
