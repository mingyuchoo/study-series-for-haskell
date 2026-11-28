{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeOperators #-}

module Presentation.API.TodoAPI
  (
    TodoAPI

  , todoServer
  ) where


import Application.UseCases.TodoUseCases
  ( createNewTodo
  , getTodo
  , removeTodo
  , updateExistingTodo
  )

import Control.Monad.IO.Class (liftIO)

import Domain.Repositories.TodoRepository
  ( NewTodo
  , Todo
  , TodoRepository (getAllTodos)
  , ValidationError
  )

import Flow ((<|))

import Infrastructure.Repositories.SQLiteTodoRepository (SQLiteRepo (..))

import Servant
  ( Capture
  , Delete
  , Get
  , Handler
  , JSON
  , Post
  , Put
  , ReqBody
  , Server
  , type (:<|>) (..)
  , type (:>)
  )


type TodoAPI =
  "api" :> "todos" :> Get '[JSON] [Todo]
    :<|> "api"
      :> "todos"
      :> ReqBody '[JSON] NewTodo
      :> Post '[JSON] (Either ValidationError [Todo])
    :<|> "api" :> "todos" :> Capture "todoId" Int :> Get '[JSON] [Todo]
    :<|> "api"
      :> "todos"
      :> Capture "todoId" Int
      :> ReqBody '[JSON] Todo
      :> Put '[JSON] (Either ValidationError [Todo])
    :<|> "api" :> "todos" :> Capture "todoId" Int :> Delete '[JSON] [Todo]

todoServer :: Server TodoAPI
todoServer =
  getAll
    :<|> postOne
    :<|> getOne
    :<|> putOne
    :<|> delOne
  where
    getAll :: Handler [Todo]
    getAll = liftIO <| runSQLiteRepo getAllTodos

    postOne :: NewTodo -> Handler (Either ValidationError [Todo])
    postOne = liftIO . runSQLiteRepo . createNewTodo

    getOne :: Int -> Handler [Todo]
    getOne = liftIO . runSQLiteRepo . getTodo

    putOne :: Int -> Todo -> Handler (Either ValidationError [Todo])
    putOne todoId = liftIO . runSQLiteRepo . updateExistingTodo todoId

    delOne :: Int -> Handler [Todo]
    delOne = liftIO . runSQLiteRepo . removeTodo
