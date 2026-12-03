module Reasoning.Draft
  ( Stance (..)
  , extract
  , argument
  , fenced
  , definitions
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

sections :: [Text] -> [(Text, Text)]
sections = \case
  [] -> []
  line : rest
    | Just opened <- opening line -> case break closing rest of
        (_, []) -> []
        (body, _ : others) -> (opened, Text.intercalate "\n" body) : sections others
    | otherwise -> sections rest

fenced :: Text -> [(Text, Text)]
fenced reply = sections (Text.lines (Text.filter (/= '\r') reply))

final :: [(Stance, Text)] -> Maybe (Stance, Text)
final found = case reverse found of
  block : _ -> Just block
  [] -> Nothing

labelled :: Text -> [(Stance, Text)]
labelled reply = [(stance, body) | (opened, body) <- fenced reply, Just stance <- [stanceOf opened]]

extract :: Text -> Maybe Text
extract = fmap snd . final . filter ((== Affirmation) . fst) . labelled

definitions :: Text -> Maybe Text
definitions reply = case reverse [body | (opened, body) <- fenced reply, opened == "definitions"] of
  block : _ -> Just block
  [] -> Nothing

argument :: Text -> Maybe (Stance, Text)
argument = final . labelled

missing :: Text
missing = "The reply did not contain a fenced code block labelled lean."
