module Reasoning.Statement
  ( Statement
  , admit
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Policy qualified as Policy

newtype Statement = Statement Text
  deriving stock (Eq, Show)

marks :: [Text]
marks = [":=", "--"]

admit :: Text -> Either Text Statement
admit =
  bimap Policy.describe (Statement . Text.strip)
    . Policy.examine Policy.maxStatementBytes marks

toText :: Statement -> Text
toText (Statement text) = text
