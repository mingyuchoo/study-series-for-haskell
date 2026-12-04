module Application.Roles.Chronicle
  ( Chronicle (..)
  ) where

import Data.Text (Text)
import Kernel.Error (Error)

data Chronicle m = Chronicle
  { append :: Maybe Text -> Text -> m (Either Error ())
  , recent :: m (Either Error [Text])
  }
