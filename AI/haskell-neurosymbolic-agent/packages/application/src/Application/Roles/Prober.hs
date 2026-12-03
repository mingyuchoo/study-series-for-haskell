module Application.Roles.Prober
  ( Prober (..)
  ) where

import Kernel.Error (Error)
import Reasoning.ProjectCheck (Run)
import Reasoning.PropertyTest (Program, Runner)

newtype Prober m = Prober
  { run :: Runner -> Program -> m (Either Error Run)
  }
