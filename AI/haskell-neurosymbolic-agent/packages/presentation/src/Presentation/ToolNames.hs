module Presentation.ToolNames
  ( ToolNames
  , empty
  , resolve
  ) where

import Control.Applicative ((<|>))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity

data Known = Known
  { name :: Maybe Text
  , effect :: Maybe ToolActivity.Effect
  , subject :: Maybe Text
  }
  deriving stock (Eq, Show)

newtype ToolNames = ToolNames (Map Text Known)
  deriving stock (Eq, Show)

empty :: ToolNames
empty = ToolNames Map.empty

resolve :: ToolNames -> ToolActivity -> (ToolNames, ToolActivity)
resolve (ToolNames known) activity =
  ( ToolNames (Map.insert activity.id merged known)
  , activity
      { ToolActivity.name = merged.name
      , ToolActivity.effect = merged.effect
      , ToolActivity.subject = merged.subject
      }
  )
  where
    earlier =
      Map.findWithDefault
        Known {name = Nothing, effect = Nothing, subject = Nothing}
        activity.id
        known
    merged =
      Known
        { name = activity.name <|> earlier.name
        , effect = ToolActivity.refine earlier.effect activity.effect
        , subject = activity.subject <|> earlier.subject
        }
