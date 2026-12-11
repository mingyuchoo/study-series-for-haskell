{-# LANGUAGE OverloadedStrings #-}

module Domain.Identity.Credentials
  ( AuthError (..)
  , AuthUser (..)
  , Credential (..)
  , LoginInput (..)
  , NewAccount (..)
  , PasswordHash (..)
  , RegisterInput (..)
  , Salt (..)
  , SessionToken (..)
  , StoredCredential (..)
  , normalizeEmail
  , validateLogin
  , validateRegister
  ) where

import Data.Text qualified as T

import Domain.SharedKernel (UserId)

data AuthUser = AuthUser
  { authUserId :: !UserId
  , authUserName :: !T.Text
  , authUserEmail :: !T.Text
  }
  deriving stock (Eq, Show)

data RegisterInput = RegisterInput
  { registerName :: !T.Text
  , registerEmail :: !T.Text
  , registerPassword :: !T.Text
  }
  deriving stock (Eq, Show)

data LoginInput = LoginInput
  { loginEmail :: !T.Text
  , loginPassword :: !T.Text
  }
  deriving stock (Eq, Show)

data AuthError
  = EmptyName
  | InvalidEmail
  | WeakPassword
  | DuplicateEmail
  | InvalidCredentials
  | Unauthorized
  deriving stock (Eq, Show)

newtype Salt = Salt {saltText :: T.Text}
  deriving stock (Eq, Show)

newtype PasswordHash = PasswordHash {passwordHashText :: T.Text}
  deriving stock (Eq, Show)

newtype SessionToken = SessionToken {sessionTokenText :: T.Text}
  deriving stock (Eq, Show)

data Credential = Credential
  { credentialSalt :: !Salt
  , credentialHash :: !PasswordHash
  }
  deriving stock (Eq, Show)

data StoredCredential = StoredCredential
  { storedUser :: !AuthUser
  , storedSecret :: !Credential
  }
  deriving stock (Eq, Show)

data NewAccount = NewAccount
  { newAccountName :: !T.Text
  , newAccountEmail :: !T.Text
  , newAccountCredential :: !Credential
  , newAccountOpenedAt :: !T.Text
  }
  deriving stock (Eq, Show)

minimumPasswordLength :: Int
minimumPasswordLength = 6

normalizeEmail :: T.Text -> T.Text
normalizeEmail = T.toLower . T.strip

validateRegister :: RegisterInput -> Either AuthError RegisterInput
validateRegister input
  | T.null cleanName = Left EmptyName
  | not (isValidEmail cleanEmail) = Left InvalidEmail
  | T.length (registerPassword input) < minimumPasswordLength = Left WeakPassword
  | otherwise = Right input {registerName = cleanName, registerEmail = cleanEmail}
  where
    cleanName = T.strip (registerName input)
    cleanEmail = normalizeEmail (registerEmail input)

validateLogin :: LoginInput -> Either AuthError LoginInput
validateLogin input
  | not (isValidEmail cleanEmail) = Left InvalidEmail
  | T.null (loginPassword input) = Left InvalidCredentials
  | otherwise = Right input {loginEmail = cleanEmail}
  where
    cleanEmail = normalizeEmail (loginEmail input)

isValidEmail :: T.Text -> Bool
isValidEmail email =
  case T.splitOn "@" email of
    [localPart, domainPart] ->
      not (T.null localPart)
        && not (T.null domainPart)
        && T.isInfixOf "." domainPart
        && not (T.isPrefixOf "." domainPart)
        && not (T.isSuffixOf "." domainPart)
    _ -> False
