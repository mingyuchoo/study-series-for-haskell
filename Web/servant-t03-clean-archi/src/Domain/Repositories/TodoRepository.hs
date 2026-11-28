module Domain.Repositories.TodoRepository
  (
    TodoRepository (..)

  , module Domain.Repositories.Entities.Todo
  ) where


import Domain.Repositories.Entities.Todo


class (Monad m) => TodoRepository m where
  getAllTodos :: m [Todo]

  getTodoById :: Int -> m [Todo]

  createTodo :: NewTodo -> m (Either ValidationError [Todo])

  updateTodo :: Int -> Todo -> m (Either ValidationError [Todo])

  deleteTodo :: Int -> m [Todo]
