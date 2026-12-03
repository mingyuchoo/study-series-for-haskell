module Reasoning.Draft
  ( Stance (..)
  , extract
  , argument
  , label
  , missing
  ) where

import Data.Text (Text)
import Data.Text qualified as Text

data Stance = Affirmation | Refutation
  deriving stock (Eq, Show)

fence :: Text
fence = "```"

stanceOf :: Text -> Maybe Stance
stanceOf = \case
  "lean" -> Just Affirmation
  "lean4" -> Just Affirmation
  "refutation" -> Just Refutation
  _ -> Nothing

label :: Stance -> Text
label = \case
  Affirmation -> "lean"
  Refutation -> "refutation"

opening :: Text -> Maybe Text
opening = fmap (Text.toLower . Text.strip) . Text.stripPrefix fence . Text.strip

closing :: Text -> Bool
closing line = Text.strip line == fence

blocks :: [Text] -> [(Stance, Text)]
blocks = \case
  [] -> []
  line : rest
    | Just opened <- opening line -> case break closing rest of
        (_, []) -> []
        (body, _ : others) ->
          maybe
            id
            (\stance -> ((stance, Text.intercalate "\n" body) :))
            (stanceOf opened)
            (blocks others)
    | otherwise -> blocks rest

final :: [(Stance, Text)] -> Maybe (Stance, Text)
final found = case reverse found of
  block : _ -> Just block
  [] -> Nothing

labelled :: Text -> [(Stance, Text)]
labelled reply = blocks (Text.lines (Text.filter (/= '\r') reply))

extract :: Text -> Maybe Text
extract = fmap snd . final . filter ((== Affirmation) . fst) . labelled

argument :: Text -> Maybe (Stance, Text)
argument = final . labelled

missing :: Text
missing = "The reply did not contain a fenced code block labelled lean."
