module Domain.Identity.User
  ( User (..)
  ) where

import Data.Text qualified as T

import Domain.SharedKernel (UserId)

data User = User
  { userId :: !(Maybe UserId)
  , userName :: !T.Text
  }
  deriving stock (Eq, Show)
