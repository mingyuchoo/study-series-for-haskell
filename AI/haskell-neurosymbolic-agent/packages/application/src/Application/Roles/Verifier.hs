module Application.Roles.Verifier
  ( Verifier (..)
  ) where

import Data.Text (Text)
import Kernel.Error (Error)
import Reasoning.Inquiry (Inquiry)
import Reasoning.Library (Library)
import Reasoning.Report (Report)

data Verifier m = Verifier
  { name :: Text
  , libraries :: [Library]
  , check :: Inquiry -> m (Either Error Report)
  }
