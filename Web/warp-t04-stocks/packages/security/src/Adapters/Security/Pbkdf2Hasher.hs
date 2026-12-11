module Adapters.Security.Pbkdf2Hasher
  ( pbkdf2Hasher
  ) where

import Application.Identity.Roles (PasswordHasher (..))

import Crypto.KDF.PBKDF2 qualified as PBKDF2

import Data.ByteArray (constEq)
import Data.ByteString (ByteString)
import Data.ByteString.Base16 qualified as Base16
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

import Domain.Identity.Credentials (Credential (..), PasswordHash (..), Salt (..))

pbkdf2Hasher :: PasswordHasher
pbkdf2Hasher =
  PasswordHasher
    { derivePasswordHash = deriveHash
    , matchesPassword = matches
    }

pbkdf2Params :: PBKDF2.Parameters
pbkdf2Params =
  PBKDF2.Parameters
    { PBKDF2.iterCounts = 12000
    , PBKDF2.outputLength = 32
    }

deriveHash :: Salt -> T.Text -> PasswordHash
deriveHash (Salt salt) password =
  let derived :: ByteString
      derived = PBKDF2.fastPBKDF2_SHA256 pbkdf2Params (TE.encodeUtf8 password) (TE.encodeUtf8 salt)
   in PasswordHash (TE.decodeUtf8 (Base16.encode derived))

matches :: Credential -> T.Text -> Bool
matches credential candidate =
  constEq
    (TE.encodeUtf8 (passwordHashText (credentialHash credential)))
    (TE.encodeUtf8 (passwordHashText (deriveHash (credentialSalt credential) candidate)))
