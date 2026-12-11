module Domain.SharedKernel
  ( UserId (..)
  ) where

newtype UserId = UserId {userIdNumber :: Int}
  deriving stock (Eq, Ord, Show)
