{-# LANGUAGE FlexibleContexts      #-}
{-# LANGUAGE FlexibleInstances     #-}
{-# LANGUAGE MultiParamTypeClasses #-}

module TodoRepo
  ( MonadTodoRepo (..)
  , TodoRepoError (..)
  ) where

import Control.Monad.Except

import Data.Text (Text)

import TodoTypes

data TodoRepoError = TodoNotFound Int
                   | DatabaseError Text
                   | ValidationError Text
  deriving (Eq, Show)

class (Monad m) => MonadTodoRepo m where
  getAllTodos :: m [Todo]

  insertTodo :: Todo -> m Todo

  updateTodo :: Int -> Todo -> m ()

  deleteTodo :: Int -> m ()

  initializeDb :: m ()
