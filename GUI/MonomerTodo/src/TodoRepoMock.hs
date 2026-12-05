{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}

module TodoRepoMock
  ( MockM
  , runMockM
  ) where

import Control.Monad.State

import TodoRepo

import TodoTypes

type MockM = State [Todo]

runMockM :: [Todo] -> MockM a -> (a, [Todo])
runMockM initialState action = runState action initialState

instance MonadTodoRepo MockM where
  getAllTodos = get

  insertTodo todo = do
    todos <- get
    let newTodos = todo : todos
    put newTodos
    return todo

  updateTodo todoId todo = do
    todos <- get
    let updatedTodos = map replaceMatching todos
    put updatedTodos
    where
      replaceMatching t
        | _todoId t == fromIntegral todoId = todo
        | otherwise = t

  deleteTodo todoId = do
    todos <- get
    let filteredTodos = filter (\t -> _todoId t /= fromIntegral todoId) todos
    put filteredTodos

  initializeDb = return ()
