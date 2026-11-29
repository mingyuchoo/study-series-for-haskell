module Luck.Error
  ( DomainError (..)
  ) where

import Data.Text (Text)

data DomainError = ValidationError Text
                 | EmailTaken
                 | InvalidCredentials
                 | Forbidden Text
                 | Conflict Text
                 | NotFound Text
                 | TooManyAttempts Text
                 | TokenFailure
                 | InternalError Text
  deriving stock (Show, Eq)
