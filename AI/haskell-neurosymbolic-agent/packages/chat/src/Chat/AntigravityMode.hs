module Chat.AntigravityMode
  ( AntigravityMode (..)
  , all
  , toText
  , ofText
  ) where

import Data.List (find)
import Data.Text (Text)
import Prelude hiding (all)

data AntigravityMode
  = Default
  | AcceptEdits
  | Auto
  | Plan
  deriving stock (Eq, Show, Enum, Bounded)

all :: [AntigravityMode]
all = [minBound .. maxBound]

toText :: AntigravityMode -> Text
toText = \case
  Default -> "default"
  AcceptEdits -> "accept-edits"
  Auto -> "auto"
  Plan -> "plan"

ofText :: Text -> Maybe AntigravityMode
ofText value = find (\mode -> toText mode == value) all
