module Hfm.Application.Error (FileError (..)) where

import qualified Data.Text as T

data FileError = Missing
               | PermissionDenied
               | FileFailure T.Text
     deriving (Eq, Show)
