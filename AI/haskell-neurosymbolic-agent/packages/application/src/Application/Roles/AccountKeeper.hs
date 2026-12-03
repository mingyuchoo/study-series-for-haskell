module Application.Roles.AccountKeeper
  ( AccountKeeper (..)
  ) where

import Identity.AuthStatus (AuthStatus)
import Identity.Model (Model)
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Provider (Provider)

data AccountKeeper m = AccountKeeper
  { provider :: Provider
  , login :: Bool -> (Event -> m ()) -> m (Either Error AuthStatus)
  , status :: m (Either Error AuthStatus)
  , logout :: m (Either Error ())
  , models :: m (Either Error [Model])
  }
