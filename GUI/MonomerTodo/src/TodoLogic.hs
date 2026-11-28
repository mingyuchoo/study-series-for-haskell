{-# LANGUAGE FlexibleContexts #-}

module TodoLogic
  ( loadAllTodos
  , removeExistingTodo
  , saveTodo
  , updateExistingTodo
  , validateTodo
  ) where

import Control.Lens
import Control.Monad.IO.Class

import Data.Text (Text)
import Data.Text qualified as T

import TodoRepo

import TodoTypes

loadAllTodos :: (MonadTodoRepo m, MonadIO m) => m [Todo]
loadAllTodos = getAllTodos

saveTodo :: (MonadTodoRepo m, MonadIO m) => Todo -> m Todo
saveTodo todo = case validateTodo todo of
  Left err    -> error $ T.unpack err
  Right valid -> insertTodo valid

updateExistingTodo :: (MonadTodoRepo m, MonadIO m) => Int -> Todo -> m ()
updateExistingTodo idx todo = case validateTodo todo of
  Left err    -> error $ T.unpack err
  Right valid -> updateTodo idx valid

removeExistingTodo :: (MonadTodoRepo m, MonadIO m) => Int -> m ()
removeExistingTodo = deleteTodo

validateTodo :: Todo -> Either Text Todo
validateTodo todo
  | T.null (todo ^. description) = Left "Description cannot be empty"
  | T.length (todo ^. description) > 200 = Left "Description too long (max 200 characters)"
  | otherwise = Right todo
