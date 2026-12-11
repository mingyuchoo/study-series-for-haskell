{-# LANGUAGE OverloadedStrings #-}

module Domain.Auth
  ( AuthError (..)
  , AuthUser (..)
  , LoginInput (..)
  , RegisterInput (..)
  , hashPassword
  , normalizeEmail
  , validateLogin
  , validateRegister
  , verifyPassword
  ) where

import Crypto.KDF.PBKDF2 qualified as PBKDF2

import Data.ByteArray (constEq)
import Data.ByteString (ByteString)
import Data.ByteString.Base16 qualified as Base16
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

data AuthUser = AuthUser
  { authUserId :: !Int
  , authUserName :: !T.Text
  , authUserEmail :: !T.Text
  }
  deriving (Eq, Show)

data RegisterInput = RegisterInput
  { registerName :: !T.Text
  , registerEmail :: !T.Text
  , registerPassword :: !T.Text
  }
  deriving (Eq, Show)

data LoginInput = LoginInput
  { loginEmail :: !T.Text
  , loginPassword :: !T.Text
  }
  deriving (Eq, Show)

data AuthError
  = EmptyName
  | InvalidEmail
  | WeakPassword
  | DuplicateEmail
  | InvalidCredentials
  | Unauthorized
  deriving (Eq, Show)

normalizeEmail :: T.Text -> T.Text
normalizeEmail = T.toLower . T.strip

validateRegister :: RegisterInput -> Either AuthError RegisterInput
validateRegister inp
  | T.null cleanName = Left EmptyName
  | not (isValidEmail cleanEmail) = Left InvalidEmail
  | T.length (registerPassword inp) < 6 = Left WeakPassword
  | otherwise =
      Right
        RegisterInput
          { registerName = cleanName
          , registerEmail = cleanEmail
          , registerPassword = registerPassword inp
          }
  where
    cleanName = T.strip (registerName inp)
    cleanEmail = normalizeEmail (registerEmail inp)

validateLogin :: LoginInput -> Either AuthError LoginInput
validateLogin inp
  | not (isValidEmail cleanEmail) = Left InvalidEmail
  | T.null (loginPassword inp) = Left InvalidCredentials
  | otherwise =
      Right
        LoginInput
          { loginEmail = cleanEmail
          , loginPassword = loginPassword inp
          }
  where
    cleanEmail = normalizeEmail (loginEmail inp)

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

pbkdf2Params :: PBKDF2.Parameters
pbkdf2Params =
  PBKDF2.Parameters
    { PBKDF2.iterCounts = 12000
    , PBKDF2.outputLength = 32
    }

hashPassword :: T.Text -> T.Text -> T.Text
hashPassword salt password =
  let derived :: ByteString
      derived =
        PBKDF2.fastPBKDF2_SHA256
          pbkdf2Params
          (TE.encodeUtf8 password)
          (TE.encodeUtf8 salt)
   in TE.decodeUtf8 (Base16.encode derived)

verifyPassword :: T.Text -> T.Text -> T.Text -> Bool
verifyPassword salt storedHash candidatePassword =
  constEq
    (TE.encodeUtf8 storedHash)
    (TE.encodeUtf8 (hashPassword salt candidatePassword))
