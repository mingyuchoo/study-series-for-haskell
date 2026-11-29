{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Web.Form
  ( FormError (..)
  , parseNewTodo
  , parsePatch
  , parseStatusChange
  , renderFormError
  ) where

import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (Day, UTCTime)
import Data.Time.Format (defaultTimeLocale, parseTimeM)
import Todo.Core.Repository (NewTodo (..), TodoPatch (..), emptyPatch)
import Todo.Core.Types
  ( Priority (..)
  , Status
  , Tag
  , Title
  , defaultListId
  , priorityFromName
  , statusFromName
  )
import Todo.Core.Validation
  ( ValidationError
  , mkListId
  , mkTags
  , mkTitle
  , renderValidationError
  , validateDueOn
  )

data FormError = MissingField Text
               | UnknownStatusValue Text
               | UnknownPriorityValue Text
               | MalformedDate Text
               | RejectedValue ValidationError
  deriving stock (Eq, Show)

parseNewTodo :: UTCTime -> Day -> [(Text, Text)] -> Either FormError NewTodo
parseNewTodo now today fields = do
  rawTitle <- required "title" fields
  title <- parseTitle rawTitle
  listId <- case optional "list" fields of
    Nothing  -> pure defaultListId
    Just raw -> first RejectedValue (mkListId raw)
  priority <- maybe (pure Normal) parsePriority (optional "priority" fields)
  tags <- parseTags fields
  dueOn <- parseDueOn (optional "due" fields)
  validated <- first RejectedValue (validateDueOn today dueOn)
  pure
    NewTodo
      { newTitle = title
      , newListId = listId
      , newPriority = priority
      , newTags = tags
      , newDueOn = validated
      , newCreatedAt = now
      }

parsePatch :: [(Text, Text)] -> Either FormError TodoPatch
parsePatch fields = do
  title <- traverse parseTitle (optional "title" fields)
  listId <- traverse (first RejectedValue . mkListId) (optional "list" fields)
  priority <- traverse parsePriority (optional "priority" fields)
  tags <- if hasField "tags" fields then Just <$> parseTags fields else pure Nothing
  dueOn <-
    if hasField "due" fields
      then Just <$> parseDueOn (optional "due" fields)
      else pure Nothing
  pure
    emptyPatch
      { patchTitle = title
      , patchListId = listId
      , patchPriority = priority
      , patchTags = tags
      , patchDueOn = dueOn
      }

parseStatusChange :: [(Text, Text)] -> Either FormError Status
parseStatusChange fields = do
  raw <- required "status" fields
  maybe (Left (UnknownStatusValue raw)) Right (statusFromName raw)

renderFormError :: FormError -> Text
renderFormError err = case err of
  MissingField name             -> "값이 필요합니다: " <> name
  UnknownStatusValue raw        -> "알 수 없는 상태입니다: " <> raw
  UnknownPriorityValue raw      -> "알 수 없는 우선순위입니다: " <> raw
  MalformedDate raw             -> "날짜 형식이 아닙니다: " <> raw
  RejectedValue validationError -> renderValidationError validationError


optional :: Text -> [(Text, Text)] -> Maybe Text
optional key fields =
  case [value | (k, value) <- fields, k == key, not (T.null value)] of
    (value : _) -> Just value
    []          -> Nothing

hasField :: Text -> [(Text, Text)] -> Bool
hasField key = any ((== key) . fst)

required :: Text -> [(Text, Text)] -> Either FormError Text
required key fields = maybe (Left (MissingField key)) Right (optional key fields)


parseTitle :: Text -> Either FormError Title
parseTitle = first RejectedValue . mkTitle

parsePriority :: Text -> Either FormError Priority
parsePriority raw = maybe (Left (UnknownPriorityValue raw)) Right (priorityFromName raw)

parseTags :: [(Text, Text)] -> Either FormError (Set Tag)
parseTags fields = case optional "tags" fields of
  Nothing  -> pure Set.empty
  Just raw -> first RejectedValue (mkTags (T.words raw))

parseDueOn :: Maybe Text -> Either FormError (Maybe Day)
parseDueOn Nothing = pure Nothing
parseDueOn (Just raw) =
  maybe (Left (MalformedDate raw)) (pure . Just) (parseDay raw)

parseDay :: Text -> Maybe Day
parseDay raw = parseTimeM True defaultTimeLocale "%Y-%m-%d" (T.unpack raw)

first :: (a -> c) -> Either a b -> Either c b
first f = either (Left . f) Right
