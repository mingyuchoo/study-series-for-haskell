module Application.Contexts.ChangeDirectory
  ( resolve
  , complete
  ) where

import Application.Roles.Navigator (Navigator)
import Application.Roles.Navigator qualified as Navigator
import Data.Text (Text)
import Kernel.Error (Error)

resolve :: Navigator m -> Text -> m (Either Error Text)
resolve navigator = navigator.resolve

complete :: Navigator m -> Text -> m [Text]
complete navigator = navigator.subdirectories
