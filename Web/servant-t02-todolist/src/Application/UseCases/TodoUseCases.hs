module Application.UseCases.TodoUseCases
  (
    createNewTodo
  , getTodo
  , getTodoList
  , removeTodo
  , updateExistingTodo

  , TodoRepository (getAllTodos, getTodoById, createTodo, updateTodo, deleteTodo)
  ) where


import Domain.Repositories.Entities.Todo (NewTodo, Todo, ValidationError)
import Domain.Repositories.TodoRepository
  ( TodoRepository (..)
  , createTodo
  , deleteTodo
  , getAllTodos
  , getTodoById
  , updateTodo
  )


getTodoList :: (TodoRepository m) => m [Todo]
getTodoList = getAllTodos

getTodo :: (TodoRepository m) => Int -> m [Todo]
getTodo = getTodoById

createNewTodo :: (TodoRepository m) => NewTodo -> m (Either ValidationError [Todo])
createNewTodo = createTodo

updateExistingTodo
  :: (TodoRepository m) => Int -> Todo -> m (Either ValidationError [Todo])
updateExistingTodo = updateTodo

removeTodo :: (TodoRepository m) => Int -> m [Todo]
removeTodo = deleteTodo
