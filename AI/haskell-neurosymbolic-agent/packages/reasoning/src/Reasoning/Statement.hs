module Reasoning.Statement
  ( Statement
  , admit
  , define
  , definitions
  , toText
  ) where

import Data.Bifunctor (bimap)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Definitions (Definitions)
import Reasoning.Policy qualified as Policy

data Statement = Statement
  { preamble :: Maybe Definitions
  , proposition :: Text
  }
  deriving stock (Eq, Show)

marks :: [Text]
marks = [":=", "--"]

admit :: Text -> Either Text Statement
admit =
  bimap
    Policy.describe
    (\proposition -> Statement {preamble = Nothing, proposition = Text.strip proposition})
    . Policy.examine Policy.maxStatementBytes marks

define :: Definitions -> Statement -> Statement
define preamble statement = statement {preamble = Just preamble}

definitions :: Statement -> Maybe Definitions
definitions statement = statement.preamble

toText :: Statement -> Text
toText statement = statement.proposition
