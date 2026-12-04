module Application.Roles.Navigator
  ( Navigator (..)
  ) where

import Data.Text (Text)
import Kernel.Error (Error)

data Navigator m = Navigator
  { resolve :: Text -> m (Either Error Text)
  , subdirectories :: Text -> m [Text]
  }
