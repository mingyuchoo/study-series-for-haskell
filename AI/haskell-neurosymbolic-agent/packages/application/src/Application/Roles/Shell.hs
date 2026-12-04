module Application.Roles.Shell
  ( Shell (..)
  ) where

import Data.Text (Text)
import Kernel.Error (Error)

data Shell m = Shell
  { run :: Text -> (Text -> m ()) -> m (Either Error Int)
  , interact :: m (Either Error Int)
  }
