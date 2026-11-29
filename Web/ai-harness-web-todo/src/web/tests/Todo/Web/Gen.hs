{-# LANGUAGE OverloadedStrings #-}

module Todo.Web.Gen
  ( fixedNow
  , fixedToday
  , sampleTodo
  ) where

import Data.Set qualified as Set
import Data.Time (Day, UTCTime (..), fromGregorian, secondsToDiffTime)
import Todo.Core.Types
  ( ListId (..)
  , Priority (..)
  , Status (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  )

fixedToday :: Day
fixedToday = fromGregorian 2026 8 23

fixedNow :: UTCTime
fixedNow = UTCTime fixedToday (secondsToDiffTime 0)

sampleTodo :: Int -> Todo
sampleTodo n =
  Todo
    { todoId = TodoId n
    , todoTitle = Title "표본 할 일"
    , todoListId = ListId "inbox"
    , todoStatus = Pending
    , todoPriority = Normal
    , todoTags = Set.empty
    , todoDueOn = Nothing
    , todoCreatedAt = fixedNow
    , todoUpdatedAt = fixedNow
    }
