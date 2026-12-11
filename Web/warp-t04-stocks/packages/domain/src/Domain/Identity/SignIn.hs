module Domain.Identity.SignIn
  ( SignIn (..)
  , SignInEvent (..)
  , advanceSignIn
  , beginSignIn
  ) where

import Domain.Identity.Credentials
  ( AuthError (InvalidCredentials)
  , AuthUser
  , LoginInput
  , StoredCredential (..)
  , validateLogin
  )

data SignIn
  = AwaitingCredential !LoginInput
  | AwaitingVerification !LoginInput !StoredCredential
  | SignedIn !AuthUser
  | SignInRejected !AuthError
  deriving stock (Eq, Show)

data SignInEvent
  = CredentialFound !StoredCredential
  | CredentialMissing
  | PasswordAccepted
  | PasswordRejected
  deriving stock (Eq, Show)

beginSignIn :: LoginInput -> SignIn
beginSignIn = either SignInRejected AwaitingCredential . validateLogin

advanceSignIn :: SignIn -> SignInEvent -> SignIn
advanceSignIn (AwaitingCredential login) (CredentialFound credential) =
  AwaitingVerification login credential
advanceSignIn (AwaitingCredential _) CredentialMissing = SignInRejected InvalidCredentials
advanceSignIn (AwaitingVerification _ credential) PasswordAccepted = SignedIn (storedUser credential)
advanceSignIn (AwaitingVerification _ _) PasswordRejected = SignInRejected InvalidCredentials
advanceSignIn state _ = state
