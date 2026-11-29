{-# LANGUAGE DerivingStrategies #-}

module Todo.Core.UseCase
  ( StatusChange (..)
  , UseCaseError (..)
  , addTodo
  , archiveTodo
  , changeStatus
  , completeTodo
  , deleteTodo
  , getTodo
  , listTodos
  , reopenTodo
  , startTodo
  , updateTodo
  ) where

import Data.Maybe (fromMaybe)
import Data.Time (UTCTime)
import Todo.Core.Filter (SortOrder, TodoFilter, applyFilter)
import Todo.Core.Repository (NewTodo, TodoPatch (..), TodoRepository (..))
import Todo.Core.Status (TransitionError (..), transition)
import Todo.Core.Types (Status (..), Todo (..), TodoId)

data UseCaseError = TodoNotFound TodoId
                  | InvalidTransition TodoId TransitionError
  deriving stock (Eq, Show)

data StatusChange = StatusChange
  { changedTodo      :: Todo
  , statusWasChanged :: Bool
  }
  deriving stock (Eq, Show)

addTodo :: (TodoRepository m) => NewTodo -> m Todo
addTodo = insertTodo

listTodos :: (TodoRepository m) => TodoFilter -> SortOrder -> m [Todo]
listTodos f order = applyFilter f order <$> allTodos

getTodo :: (TodoRepository m) => TodoId -> m (Either UseCaseError Todo)
getTodo tid = maybe (Left (TodoNotFound tid)) Right <$> findTodo tid

changeStatus
  :: (TodoRepository m)
  => UTCTime
  -> Status
  -> TodoId
  -> m (Either UseCaseError StatusChange)
changeStatus now target tid = do
  found <- findTodo tid
  case found of
    Nothing -> pure (Left (TodoNotFound tid))
    Just todo -> case transition (todoStatus todo) target of
      Left (SameStatus _) ->
        pure (Right (StatusChange todo False))
      Left err ->
        pure (Left (InvalidTransition tid err))
      Right next -> do
        let updated = todo{todoStatus = next, todoUpdatedAt = now}
        stored <- replaceTodo updated
        pure $
          if stored
            then Right (StatusChange updated True)
            else Left (TodoNotFound tid)

startTodo :: (TodoRepository m) => UTCTime -> TodoId -> m (Either UseCaseError StatusChange)
startTodo now = changeStatus now InProgress

completeTodo :: (TodoRepository m) => UTCTime -> TodoId -> m (Either UseCaseError StatusChange)
completeTodo now = changeStatus now Done

reopenTodo :: (TodoRepository m) => UTCTime -> TodoId -> m (Either UseCaseError StatusChange)
reopenTodo now = changeStatus now Pending

archiveTodo :: (TodoRepository m) => UTCTime -> TodoId -> m (Either UseCaseError StatusChange)
archiveTodo now = changeStatus now Archived

updateTodo
  :: (TodoRepository m)
  => UTCTime
  -> TodoPatch
  -> TodoId
  -> m (Either UseCaseError Todo)
updateTodo now patch tid = do
  found <- findTodo tid
  case found of
    Nothing -> pure (Left (TodoNotFound tid))
    Just todo -> do
      let updated =
            todo
              { todoTitle = fromMaybe (todoTitle todo) (patchTitle patch)
              , todoListId = fromMaybe (todoListId todo) (patchListId patch)
              , todoPriority = fromMaybe (todoPriority todo) (patchPriority patch)
              , todoTags = fromMaybe (todoTags todo) (patchTags patch)
              , todoDueOn = fromMaybe (todoDueOn todo) (patchDueOn patch)
              , todoUpdatedAt = now
              }
      stored <- replaceTodo updated
      pure $
        if stored
          then Right updated
          else Left (TodoNotFound tid)

deleteTodo :: (TodoRepository m) => TodoId -> m (Either UseCaseError ())
deleteTodo tid = do
  removed <- removeTodo tid
  pure $ if removed then Right () else Left (TodoNotFound tid)
