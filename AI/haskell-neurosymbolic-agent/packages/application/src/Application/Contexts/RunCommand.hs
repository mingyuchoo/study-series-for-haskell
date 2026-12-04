module Application.Contexts.RunCommand
  ( run
  , open
  ) where

import Application.Roles.Shell (Shell)
import Application.Roles.Shell qualified as Shell
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error

run :: (Applicative m) => Shell m -> (Text -> m ()) -> Text -> m (Either Error Int)
run shell emit command
  | Text.null (Text.strip command) =
      pure (Left (Error.InvalidInput "There is no command to run"))
  | otherwise = shell.run command emit

open :: Shell m -> m (Either Error Int)
open shell = shell.interact
