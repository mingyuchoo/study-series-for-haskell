{-# LANGUAGE FlexibleInstances          #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE RecordWildCards            #-}

module Infrastructure.Repositories.SQLiteTodoRepository
  ( SQLiteRepo (..)
  , deleteTodoById
  , insertTodo
  , migrate
  , selectAllTodos
  , selectTodoById
  , updateTodoById
  , withConn
  ) where


import Control.Exception (try)
import Control.Monad (void)

import Data.Text qualified as T
import Data.Time (getCurrentTime)

import Database.SQLite.Simple
  ( Connection
  , Only (Only)
  , close
  , execute
  , execute_
  , lastInsertRowId
  , open
  , query
  , query_
  )

import Domain.Repositories.Entities.Todo (validateTodoTitle)
import Domain.Repositories.TodoRepository
  ( NewTodo (newTodoPriority, newTodoTitle)
  , Todo (Todo, priority, status, todoTitle)
  , TodoRepository (..)
  , ValidationError (..)
  )

import Flow ((<|))


newtype SQLiteRepo a = SQLiteRepo { runSQLiteRepo :: IO a }
  deriving (Applicative, Functor, Monad)

instance TodoRepository SQLiteRepo where
  getAllTodos = SQLiteRepo selectAllTodos
  getTodoById = SQLiteRepo . selectTodoById
  createTodo = SQLiteRepo . insertTodo
  updateTodo tid = SQLiteRepo . updateTodoById tid
  deleteTodo = SQLiteRepo . deleteTodoById

withConn :: (Connection -> IO a) -> IO a
withConn action = do
  conn <- open "haskell_todo.db"
  result <- action conn
  close conn
  pure result

migrate :: IO ()
migrate =
  withConn <| \conn -> do
    execute_ conn "DROP TABLE IF EXISTS haskell_todo"
    execute_
      conn
      "CREATE TABLE IF NOT EXISTS haskell_todo (todoId INTEGER PRIMARY KEY AUTOINCREMENT, todoTitle TEXT NOT NULL, createdAt TEXT NOT NULL, priority TEXT NOT NULL, status TEXT NOT NULL)"


selectAllTodos :: IO [Todo]
selectAllTodos =
  withConn <| \conn ->
    query_ conn "SELECT todoId, todoTitle, createdAt, priority, status FROM haskell_todo"

selectTodoById :: Int -> IO [Todo]
selectTodoById todoId =
  withConn <| \conn ->
    query
      conn
      "SELECT todoId, todoTitle, createdAt, priority, status FROM haskell_todo WHERE todoId = ?"
      (Only todoId)

insertTodo :: NewTodo -> IO (Either ValidationError [Todo])
insertTodo newTodo =
  case validateTodoTitle (newTodoTitle newTodo) of
    Left err -> pure <| Left err
    Right () -> do
      result <- try (insertTodoInDb newTodo) :: IO (Either IOError [Todo])
      case result of
        Left e -> pure <| Left <| ValidationError <| "Database error: " <> T.pack (show e)
        Right todos -> pure <| Right todos
  where
    insertTodoInDb :: NewTodo -> IO [Todo]
    insertTodoInDb todo =
      withConn <| \conn -> do
        currentTime <- getCurrentTime
        execute
          conn
          "INSERT INTO haskell_todo (todoTitle, createdAt, priority, status) VALUES (?, ?, ?, ?)"
          (newTodoTitle todo, currentTime, show (newTodoPriority todo), "Todo" :: String)
        rowId <- lastInsertRowId conn
        query
          conn
          "SELECT todoId, todoTitle, createdAt, priority, status FROM haskell_todo WHERE todoId = ?"
          (Only rowId)

updateTodoById :: Int -> Todo -> IO (Either ValidationError [Todo])
updateTodoById todoId' todo =
  case validateTodoTitle (todoTitle todo) of
    Left err -> pure <| Left err
    Right () -> do
      result <- try (updateTodoInDb todoId' todo) :: IO (Either IOError [Todo])
      case result of
        Left e -> pure <| Left <| ValidationError <| "Database error: " <> T.pack (show e)
        Right todos -> pure <| Right todos
  where
    updateTodoInDb :: Int -> Todo -> IO [Todo]
    updateTodoInDb tid Todo {..} =
      withConn <| \conn -> do
        let priorityStr = show priority
        let statusStr = show status

        void <|
          execute
            conn
            "UPDATE haskell_todo SET todoTitle = ?, priority = ?, status = ? WHERE todoId = ?"
            (todoTitle, priorityStr, statusStr, tid)

        query
          conn
          "SELECT todoId, todoTitle, createdAt, priority, status FROM haskell_todo WHERE todoId = ?"
          (Only tid)

deleteTodoById :: Int -> IO [Todo]
deleteTodoById todoId =
  withConn <| \conn -> do
    todo <-
      query
        conn
        "SELECT todoId, todoTitle, createdAt, priority, status FROM haskell_todo WHERE todoId = ?"
        (Only todoId)

    void <| execute conn "DELETE FROM haskell_todo WHERE todoId = ?" (Only todoId)

    pure todo
