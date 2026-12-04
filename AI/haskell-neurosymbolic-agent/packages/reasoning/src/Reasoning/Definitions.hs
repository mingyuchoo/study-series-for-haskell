module Reasoning.Definitions
  ( Definitions
  , admit
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Reasoning.Policy qualified as Policy

newtype Definitions = Definitions Text
  deriving stock (Eq, Show)

admit :: Text -> Either Text Definitions
admit =
  bimap Policy.describe (Definitions . Policy.tidy)
    . Policy.examineWith Policy.definitionWords Policy.maxDefinitionsBytes []

toText :: Definitions -> Text
toText (Definitions text) = text
