module Application.Contexts.ManageAccount
  ( status
  , logout
  , models
  ) where

import Application.Roles.AccountKeeper (AccountKeeper)
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Identity.AuthStatus (AuthStatus)
import Identity.Model (Model)
import Kernel.Error (Error)

status :: AccountKeeper m -> m (Either Error AuthStatus)
status keeper = keeper.status

logout :: AccountKeeper m -> m (Either Error ())
logout keeper = keeper.logout

models :: AccountKeeper m -> m (Either Error [Model])
models keeper = keeper.models
