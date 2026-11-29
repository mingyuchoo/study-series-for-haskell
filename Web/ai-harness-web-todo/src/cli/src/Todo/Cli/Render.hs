{-# LANGUAGE OverloadedStrings #-}

module Todo.Cli.Render
  ( renderTodoLine
  , renderTodoList
  , renderUseCaseError
  ) where

import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Todo.Core.Status (TransitionError (..))
import Todo.Core.Types
  ( Priority (..)
  , Tag (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  , statusName
  )
import Todo.Core.UseCase (UseCaseError (..))

renderTodoLine :: Todo -> Text
renderTodoLine todo =
  T.intercalate
    "  "
    ( filter
        (not . T.null)
        [ T.justifyRight 4 ' ' (T.pack (show (unTodoId (todoId todo))))
        , T.justifyLeft 11 ' ' (statusName (todoStatus todo))
        , priorityMark (todoPriority todo) <> unTitle (todoTitle todo)
        , renderTags (todoTags todo)
        , renderDue todo
        ]
    )

priorityMark :: Priority -> Text
priorityMark p = case p of
  Low    -> ""
  Normal -> ""
  High   -> "! "
  Urgent -> "!! "

renderTags :: Set Tag -> Text
renderTags tags
  | Set.null tags = ""
  | otherwise = "[" <> T.intercalate " " [unTag t | t <- Set.toAscList tags] <> "]"

renderDue :: Todo -> Text
renderDue todo = case todoDueOn todo of
  Nothing  -> ""
  Just day -> "(마감 " <> T.pack (show day) <> ")"

renderTodoList :: [Todo] -> Text
renderTodoList []    = "조건에 맞는 할 일이 없습니다."
renderTodoList todos = T.intercalate "\n" (map renderTodoLine todos)

renderUseCaseError :: UseCaseError -> Text
renderUseCaseError err = case err of
  TodoNotFound (TodoId tid) ->
    "할 일을 찾을 수 없습니다: " <> T.pack (show tid)
  InvalidTransition (TodoId tid) (SameStatus status) ->
    "할 일 " <> T.pack (show tid) <> "은(는) 이미 " <> statusName status <> " 상태입니다."
  InvalidTransition (TodoId tid) (ForbiddenTransition from to) ->
    "할 일 "
      <> T.pack (show tid)
      <> "을(를) "
      <> statusName from
      <> "에서 "
      <> statusName to
      <> "(으)로 바꿀 수 없습니다."
