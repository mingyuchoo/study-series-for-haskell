module Hfm.Application.Error
  ( FileError (..)
  ) where

import Data.Text qualified as T

data FileError = Missing
               | PermissionDenied
               | FileFailure T.Text
  deriving (Eq, Show)
