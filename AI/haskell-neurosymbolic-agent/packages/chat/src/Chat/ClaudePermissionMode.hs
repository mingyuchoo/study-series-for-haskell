module Chat.ClaudePermissionMode
  ( ClaudePermissionMode (..)
  , all
  , toText
  , ofText
  ) where

import Data.List (find)
import Data.Text (Text)
import Prelude hiding (all)

data ClaudePermissionMode
  = Default
  | AcceptEdits
  | Plan
  | Auto
  | DontAsk
  | BypassPermissions
  deriving stock (Eq, Show, Enum, Bounded)

all :: [ClaudePermissionMode]
all = [minBound .. maxBound]

toText :: ClaudePermissionMode -> Text
toText = \case
  Default -> "default"
  AcceptEdits -> "acceptEdits"
  Plan -> "plan"
  Auto -> "auto"
  DontAsk -> "dontAsk"
  BypassPermissions -> "bypassPermissions"

ofText :: Text -> Maybe ClaudePermissionMode
ofText value = find (\mode -> toText mode == value) all
