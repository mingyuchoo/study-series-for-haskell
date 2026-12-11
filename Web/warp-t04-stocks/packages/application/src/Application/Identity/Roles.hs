module Application.Identity.Roles
  ( AccountConflict (..)
  , AccountRegistry (..)
  , PasswordHasher (..)
  , SessionRegistry (..)
  , TokenIssuer (..)
  , UserDirectory (..)
  ) where

import Data.Text qualified as T

import Domain.Identity.Credentials
  ( AuthUser
  , Credential
  , NewAccount
  , PasswordHash
  , Salt
  , SessionToken
  , StoredCredential
  )
import Domain.Identity.User (User)
import Domain.SharedKernel (UserId)

data AccountConflict
  = EmailAlreadyRegistered
  deriving stock (Eq, Show)

data AccountRegistry = AccountRegistry
  { openAccount :: NewAccount -> IO (Either AccountConflict AuthUser)
  , findCredential :: T.Text -> IO (Maybe StoredCredential)
  }

data SessionRegistry = SessionRegistry
  { openSession :: SessionToken -> UserId -> T.Text -> IO ()
  , resolveSession :: SessionToken -> IO (Maybe AuthUser)
  , closeSession :: SessionToken -> IO ()
  }

data PasswordHasher = PasswordHasher
  { derivePasswordHash :: Salt -> T.Text -> PasswordHash
  , matchesPassword :: Credential -> T.Text -> Bool
  }

newtype TokenIssuer = TokenIssuer
  { issueToken :: IO T.Text
  }

data UserDirectory = UserDirectory
  { storeUser :: User -> IO User
  , findUser :: UserId -> IO (Maybe User)
  , listUsers :: IO [User]
  , renameUser :: User -> IO Bool
  , removeUser :: UserId -> IO Bool
  }
