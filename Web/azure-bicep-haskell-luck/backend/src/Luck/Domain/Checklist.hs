module Luck.Domain.Checklist
    ( ChecklistItem (..)
    , catalogKeys
    , sanitize
    , total
    , validateChecklistLabel
    ) where

import           Data.Char  (isSpace)
import qualified Data.Set   as Set
import           Data.Text  (Text)
import qualified Data.Text  as T
import           Luck.Error (DomainError (..))

data ChecklistItem = ChecklistItem
  { chKey    :: Text
  , chLabel  :: Text
  , chActive :: Bool
  }
  deriving stock (Show, Eq)

catalogKeys :: [ChecklistItem] -> Set.Set Text
catalogKeys = Set.fromList . map chKey

total :: [ChecklistItem] -> Int
total = length

sanitize :: [ChecklistItem] -> [Text] -> [Text]
sanitize cat xs =
  Set.toList (Set.intersection (catalogKeys cat) (Set.fromList xs))

validateChecklistLabel :: Text -> Either DomainError ()
validateChecklistLabel label
  | T.null l = Left (ValidationError "항목 내용을 입력하세요.")
  | T.length l > 200 = Left (ValidationError "항목 내용은 200자 이하여야 합니다.")
  | otherwise = Right ()
  where
    l = T.dropWhileEnd isSpace (T.dropWhile isSpace label)
