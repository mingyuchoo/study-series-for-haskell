module Reasoning.Draft
  ( extract
  , missing
  ) where

import Data.Text (Text)
import Data.Text qualified as Text

fence :: Text
fence = "```"

labels :: [Text]
labels = ["lean", "lean4"]

opening :: Text -> Maybe Text
opening = fmap (Text.toLower . Text.strip) . Text.stripPrefix fence . Text.strip

closing :: Text -> Bool
closing line = Text.strip line == fence

blocks :: [Text] -> [Text]
blocks = \case
  [] -> []
  line : rest
    | Just label <- opening line -> case break closing rest of
        (_, []) -> []
        (body, _ : others)
          | label `elem` labels -> Text.intercalate "\n" body : blocks others
          | otherwise -> blocks others
    | otherwise -> blocks rest

extract :: Text -> Maybe Text
extract reply = case reverse (blocks (Text.lines (Text.filter (/= '\r') reply))) of
  block : _ -> Just block
  [] -> Nothing

missing :: Text
missing = "The reply did not contain a fenced code block labelled lean."
