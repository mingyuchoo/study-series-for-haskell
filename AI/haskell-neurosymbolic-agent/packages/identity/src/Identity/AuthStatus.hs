module Identity.AuthStatus
  ( AuthStatus (..)
  , signedOut
  , requireSignedIn
  ) where

import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)

data AuthStatus = AuthStatus
  { authenticated :: Bool
  , account :: Maybe Text
  , authMethod :: Maybe Text
  }
  deriving stock (Eq, Show)

signedOut :: AuthStatus
signedOut = AuthStatus {authenticated = False, account = Nothing, authMethod = Nothing}

requireSignedIn :: Provider -> AuthStatus -> Either Error ()
requireSignedIn provider status
  | status.authenticated = Right ()
  | otherwise = Left (Error.SignedOut provider)
