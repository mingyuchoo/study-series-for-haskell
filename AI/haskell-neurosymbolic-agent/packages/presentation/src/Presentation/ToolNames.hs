module Presentation.ToolNames
  ( ToolNames
  , empty
  , resolve
  ) where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity

newtype ToolNames = ToolNames (Map Text Text)
  deriving stock (Eq, Show)

empty :: ToolNames
empty = ToolNames Map.empty

resolve :: ToolNames -> ToolActivity -> (ToolNames, ToolActivity)
resolve (ToolNames names) activity = case activity.name of
  Just name -> (ToolNames (Map.insert activity.id name names), activity)
  Nothing -> (ToolNames names, activity {ToolActivity.name = Map.lookup activity.id names})
