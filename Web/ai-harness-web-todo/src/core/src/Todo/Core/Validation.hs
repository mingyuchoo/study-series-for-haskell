{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Core.Validation
  ( ValidationError (..)
  , maxTagCount
  , maxTagLength
  , maxTitleLength
  , mkListId
  , mkTag
  , mkTags
  , mkTitle
  , renderValidationError
  , validateDueOn
  ) where

import Data.Char qualified as Char
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (Day)
import Todo.Core.Types (ListId (..), Tag (..), Title (..))

data ValidationError = EmptyTitle
                     | TitleTooLong Int
                     | EmptyTag
                     | TagTooLong Int
                     | InvalidTagCharacter Char
                     | TooManyTags Int
                     | EmptyListId
                     | DueDateInPast Day Day
  deriving stock (Eq, Show)

maxTitleLength :: Int
maxTitleLength = 200

maxTagLength :: Int
maxTagLength = 32

maxTagCount :: Int
maxTagCount = 16

mkTitle :: Text -> Either ValidationError Title
mkTitle raw
  | T.null normalized = Left EmptyTitle
  | T.length normalized > maxTitleLength = Left (TitleTooLong (T.length normalized))
  | otherwise = Right (Title normalized)
 where
  normalized = T.unwords (T.words raw)

mkTag :: Text -> Either ValidationError Tag
mkTag raw
  | T.null normalized = Left EmptyTag
  | T.length normalized > maxTagLength = Left (TagTooLong (T.length normalized))
  | otherwise = case T.find (not . isAllowedTagChar) normalized of
      Just bad -> Left (InvalidTagCharacter bad)
      Nothing  -> Right (Tag normalized)
 where
  normalized = T.toLower (T.strip raw)

isAllowedTagChar :: Char -> Bool
isAllowedTagChar c = Char.isAlphaNum c || c == '-' || c == '_'

mkTags :: [Text] -> Either ValidationError (Set Tag)
mkTags raws = do
  tags <- traverse mkTag raws
  let unique = Set.fromList tags
  if Set.size unique > maxTagCount
    then Left (TooManyTags (Set.size unique))
    else Right unique

mkListId :: Text -> Either ValidationError ListId
mkListId raw
  | T.null normalized = Left EmptyListId
  | otherwise = case mkTag normalized of
      Left EmptyTag -> Left EmptyListId
      Left err      -> Left err
      Right tag     -> Right (ListId (unTag tag))
 where
  normalized = T.strip raw

validateDueOn :: Day -> Maybe Day -> Either ValidationError (Maybe Day)
validateDueOn _ Nothing = Right Nothing
validateDueOn todayValue (Just due)
  | due < todayValue = Left (DueDateInPast due todayValue)
  | otherwise = Right (Just due)

renderValidationError :: ValidationError -> Text
renderValidationError err = case err of
  EmptyTitle -> "제목이 비어 있습니다."
  TitleTooLong n ->
    "제목이 " <> tshow n <> "자로 최대 " <> tshow maxTitleLength <> "자를 넘었습니다."
  EmptyTag -> "태그가 비어 있습니다."
  TagTooLong n ->
    "태그가 " <> tshow n <> "자로 최대 " <> tshow maxTagLength <> "자를 넘었습니다."
  InvalidTagCharacter c ->
    "태그에 허용되지 않은 문자가 있습니다: " <> T.singleton c
  TooManyTags n ->
    "태그가 " <> tshow n <> "개로 최대 " <> tshow maxTagCount <> "개를 넘었습니다."
  EmptyListId -> "목록 이름이 비어 있습니다."
  DueDateInPast due todayValue ->
    "마감일 " <> tshow due <> "이 오늘 " <> tshow todayValue <> "보다 과거입니다."

tshow :: (Show a) => a -> Text
tshow = T.pack . show
