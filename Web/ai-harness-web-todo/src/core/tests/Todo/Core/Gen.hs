{-# LANGUAGE OverloadedStrings #-}

module Todo.Core.Gen
  ( arbitraryPriority
  , arbitraryStatus
  , fixedNow
  , fixedToday
  , sampleTodo
  ) where

import Data.Set qualified as Set
import Data.Time (Day, UTCTime (..), fromGregorian, secondsToDiffTime)
import Test.QuickCheck (Gen, elements)
import Todo.Core.Types
  ( ListId (..)
  , Priority (..)
  , Status (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  )

fixedNow :: UTCTime
fixedNow = UTCTime (fromGregorian 2026 8 22) (secondsToDiffTime 0)

fixedToday :: Day
fixedToday = fromGregorian 2026 8 22

sampleTodo :: Int -> Todo
sampleTodo n =
  Todo
    { todoId = TodoId n
    , todoTitle = Title "예시 할 일"
    , todoListId = ListId "inbox"
    , todoStatus = Pending
    , todoPriority = Normal
    , todoTags = Set.empty
    , todoDueOn = Nothing
    , todoCreatedAt = fixedNow
    , todoUpdatedAt = fixedNow
    }

arbitraryStatus :: Gen Status
arbitraryStatus = elements [minBound .. maxBound]

arbitraryPriority :: Gen Priority
arbitraryPriority = elements [minBound .. maxBound]
