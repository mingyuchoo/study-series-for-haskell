module Presentation.PathCompletion
  ( Outcome (..)
  , typed
  , line
  , apply
  , listing
  ) where

import Data.Text (Text)
import Data.Text qualified as Text

data Outcome
  = NoMatch
  | Filled Text
  | Narrowed Text [Text]
  deriving stock (Eq, Show)

command :: Text
command = "/cd "

maxListed :: Int
maxListed = 12

typed :: Text -> Maybe Text
typed contents = Text.stripStart <$> Text.stripPrefix command contents

line :: Text -> Text
line path = command <> path

common :: Text -> Text -> Text
common left right = maybe "" (\(shared, _, _) -> shared) (Text.commonPrefixes left right)

apply :: Text -> [Text] -> Outcome
apply partial = \case
  [] -> NoMatch
  [name] -> Filled (parent <> name <> "/")
  names@(first : rest) -> Narrowed (parent <> foldl common first rest) names
  where
    parent = fst (Text.breakOnEnd "/" partial)

listing :: [Text] -> Text
listing names = "Directories: " <> Text.intercalate "  " (map (<> "/") shown) <> more
  where
    shown = take maxListed names
    hidden = length names - length shown
    more
      | hidden > 0 = "  … and " <> Text.pack (show hidden) <> " more"
      | otherwise = ""
