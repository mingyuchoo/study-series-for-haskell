{-# LANGUAGE DataKinds     #-}
{-# LANGUAGE TypeOperators #-}

module Todo.Api.Routes
  ( TodoApi
  , todoApi
  ) where

import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Servant.API
import Todo.Api.Types (NewTodoDto, PatchTodoDto, StatusDto, TodoDto)

type TodoApi =
  "todos" :> QueryParam "status" Text :> QueryParam "tag" Text :> QueryParam "list" Text :> Get '[JSON] [TodoDto]
    :<|> "todos" :> ReqBody '[JSON] NewTodoDto :> PostCreated '[JSON] TodoDto
    :<|> "todos" :> Capture "todoId" Int :> Get '[JSON] TodoDto
    :<|> "todos" :> Capture "todoId" Int :> ReqBody '[JSON] PatchTodoDto :> Patch '[JSON] TodoDto
    :<|> "todos" :> Capture "todoId" Int :> "status" :> ReqBody '[JSON] StatusDto :> Put '[JSON] TodoDto
    :<|> "todos" :> Capture "todoId" Int :> DeleteNoContent

todoApi :: Proxy TodoApi
todoApi = Proxy
