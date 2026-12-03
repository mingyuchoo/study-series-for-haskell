module Application.Contexts.CheckProject
  ( run
  ) where

import Application.Roles.Checker (Checker)
import Application.Roles.Checker qualified as Checker
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Kernel.Error (Error)
import Kernel.Event qualified as Event
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.ProjectCheck (Command)
import Reasoning.ProjectCheck qualified as ProjectCheck

run
  :: (Monad m)
  => Checker m
  -> Operator m
  -> Command
  -> m (Either Error VerificationActivity)
run checker operator command = do
  report Activity.Progress {stage = Activity.Testing, attempt = 1, limit = 1}
  finished <- checker.run command
  case finished of
    Left failure -> pure (Left failure)
    Right result -> Right found <$ report found
      where
        found = ProjectCheck.verdict command result
  where
    report = operator.emit . Event.Verification
