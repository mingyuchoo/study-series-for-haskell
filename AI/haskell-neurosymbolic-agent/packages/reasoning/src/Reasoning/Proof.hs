module Reasoning.Proof
  ( Proof
  , admit
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Policy qualified as Policy

newtype Proof = Proof Text
  deriving stock (Eq, Show)

isBlank :: Text -> Bool
isBlank = Text.null . Text.strip

trim :: Text -> Text
trim = Text.intercalate "\n" . dropWhile isBlank . Text.lines . Text.stripEnd

admit :: Text -> Either Text Proof
admit = bimap Policy.describe (Proof . trim) . Policy.examine Policy.maxProofBytes []

toText :: Proof -> Text
toText (Proof text) = text
