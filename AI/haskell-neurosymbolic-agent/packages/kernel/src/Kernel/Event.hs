module Kernel.Event
  ( Event (..)
  ) where

import Data.Text qualified as Text
import Kernel.ToolActivity (ToolActivity)
import Kernel.VerificationActivity (VerificationActivity)

data Event
  = Authorization {url :: Text.Text, code :: Maybe Text.Text}
  | Session Text.Text
  | Text Text.Text
  | Tool ToolActivity
  | Status Text.Text
  | Verification VerificationActivity
  deriving stock (Eq, Show)
