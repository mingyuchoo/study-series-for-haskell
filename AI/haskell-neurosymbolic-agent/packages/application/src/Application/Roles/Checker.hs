module Application.Roles.Checker
  ( Checker (..)
  ) where

import Kernel.Error (Error)
import Reasoning.ProjectCheck (Command, Run)

newtype Checker m = Checker
  { run :: Command -> m (Either Error Run)
  }
