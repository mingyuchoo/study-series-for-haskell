module Reasoning.Definitions
  ( Definitions
  , admit
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Policy qualified as Policy

newtype Definitions = Definitions Text
  deriving stock (Eq, Show)

isBlank :: Text -> Bool
isBlank = Text.null . Text.strip

trim :: Text -> Text
trim = Text.intercalate "\n" . dropWhile isBlank . Text.lines . Text.stripEnd

admit :: Text -> Either Text Definitions
admit =
  bimap Policy.describe (Definitions . trim)
    . Policy.examineWith Policy.definitionWords Policy.maxDefinitionsBytes []

toText :: Definitions -> Text
toText (Definitions text) = text
