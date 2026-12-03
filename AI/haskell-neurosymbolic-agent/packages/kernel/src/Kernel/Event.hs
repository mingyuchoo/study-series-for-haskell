module Kernel.Event
  ( Event (..)
  ) where

import Data.Text qualified as Text
import Kernel.ToolActivity (ToolActivity)

data Event
  = Authorization {url :: Text.Text, code :: Maybe Text.Text}
  | Session Text.Text
  | Text Text.Text
  | Tool ToolActivity
  | Status Text.Text
  deriving stock (Eq, Show)
