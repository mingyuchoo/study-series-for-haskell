module Domain.Identity.Registration
  ( Registration (..)
  , RegistrationEvent (..)
  , advanceRegistration
  , beginRegistration
  ) where

import Domain.Identity.Credentials
  ( AuthError (DuplicateEmail)
  , AuthUser
  , RegisterInput
  , validateRegister
  )

data Registration
  = AwaitingAccount !RegisterInput
  | Registered !AuthUser
  | RegistrationRejected !AuthError
  deriving stock (Eq, Show)

data RegistrationEvent
  = AccountOpened !AuthUser
  | EmailTaken
  deriving stock (Eq, Show)

beginRegistration :: RegisterInput -> Registration
beginRegistration = either RegistrationRejected AwaitingAccount . validateRegister

advanceRegistration :: Registration -> RegistrationEvent -> Registration
advanceRegistration (AwaitingAccount _) (AccountOpened user) = Registered user
advanceRegistration (AwaitingAccount _) EmailTaken = RegistrationRejected DuplicateEmail
advanceRegistration settled _ = settled
