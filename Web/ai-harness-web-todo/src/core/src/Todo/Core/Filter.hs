{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE LambdaCase         #-}

module Todo.Core.Filter
  ( SortOrder (..)
  , StatusFilter (..)
  , TodoFilter (..)
  , applyFilter
  , emptyFilter
  , matches
  , resolveStatusFilter
  , sortTodos
  ) where

import Data.List (sortOn)
import Data.Ord (Down (..))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Time (Day)
import Todo.Core.Types (ListId, Status (..), Tag, Todo (..))

data StatusFilter = AnyStatus
                  | ExactStatus Status
                  | ActiveOnly
  deriving stock (Eq, Show)

data SortOrder = ByDueDate | ByPriority | ByCreatedAt
  deriving stock (Eq, Show)

data TodoFilter = TodoFilter
  { filterStatus        :: StatusFilter
  , filterTags          :: Set Tag
  , filterListId        :: Maybe ListId
  , filterDueOnOrBefore :: Maybe Day
  }
  deriving stock (Eq, Show)

emptyFilter :: TodoFilter
emptyFilter =
  TodoFilter
    { filterStatus = AnyStatus
    , filterTags = Set.empty
    , filterListId = Nothing
    , filterDueOnOrBefore = Nothing
    }

resolveStatusFilter :: Maybe Status -> Bool -> StatusFilter
resolveStatusFilter (Just status) _ = ExactStatus status
resolveStatusFilter Nothing True    = AnyStatus
resolveStatusFilter Nothing False   = ActiveOnly

matches :: TodoFilter -> Todo -> Bool
matches f todo =
  matchesStatus (filterStatus f) (todoStatus todo)
    && filterTags f `Set.isSubsetOf` todoTags todo
    && maybe True (== todoListId todo) (filterListId f)
    && matchesDue (filterDueOnOrBefore f) (todoDueOn todo)
 where
  matchesStatus = \case
    AnyStatus -> const True
    ExactStatus wanted -> (== wanted)
    ActiveOnly -> \status -> status /= Done && status /= Archived

  matchesDue Nothing _               = True
  matchesDue (Just _) Nothing        = False
  matchesDue (Just limit) (Just due) = due <= limit

sortTodos :: SortOrder -> [Todo] -> [Todo]
sortTodos order = case order of
  ByDueDate   -> sortOn (\t -> (dueKey t, todoId t))
  ByPriority  -> sortOn (\t -> (Down (todoPriority t), dueKey t, todoId t))
  ByCreatedAt -> sortOn (\t -> (todoCreatedAt t, todoId t))
 where
  dueKey :: Todo -> (Bool, Maybe Day)
  dueKey t = (isNothingDue t, todoDueOn t)

  isNothingDue :: Todo -> Bool
  isNothingDue t = case todoDueOn t of
    Nothing -> True
    Just _  -> False

applyFilter :: TodoFilter -> SortOrder -> [Todo] -> [Todo]
applyFilter f order = sortTodos order . filter (matches f)
