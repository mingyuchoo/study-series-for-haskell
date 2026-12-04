module Reasoning.Proof
  ( Proof
  , admit
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Reasoning.Policy qualified as Policy

newtype Proof = Proof Text
  deriving stock (Eq, Show)

admit :: Text -> Either Text Proof
admit = bimap Policy.describe (Proof . Policy.tidy) . Policy.examine Policy.maxProofBytes []

toText :: Proof -> Text
toText (Proof text) = text
