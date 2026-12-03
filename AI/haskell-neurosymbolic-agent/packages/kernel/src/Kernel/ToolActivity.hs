module Kernel.ToolActivity
  ( Status (..)
  , ToolActivity (..)
  ) where

import Data.Text (Text)

data Status = Pending | Running | Completed | Failed
  deriving stock (Eq, Show)

data ToolActivity = ToolActivity
  { id :: Text
  , name :: Maybe Text
  , status :: Status
  }
  deriving stock (Eq, Show)
