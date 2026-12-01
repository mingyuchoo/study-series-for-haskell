module Kernel.Provider
  ( Provider (..)
  , all
  , name
  , displayName
  , ofText
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Prelude hiding (all)

data Provider = Claude | Codex | Antigravity
  deriving stock (Eq, Ord, Show, Enum, Bounded)

all :: [Provider]
all = [minBound .. maxBound]

name :: Provider -> Text
name = \case
  Claude -> "claude"
  Codex -> "codex"
  Antigravity -> "antigravity"

displayName :: Provider -> Text
displayName = \case
  Claude -> "Claude"
  Codex -> "ChatGPT / Codex"
  Antigravity -> "Antigravity"

ofText :: Text -> Maybe Provider
ofText value = case Text.toLower value of
  "claude" -> Just Claude
  "codex" -> Just Codex
  "chatgpt" -> Just Codex
  "antigravity" -> Just Antigravity
  "agy" -> Just Antigravity
  _ -> Nothing
