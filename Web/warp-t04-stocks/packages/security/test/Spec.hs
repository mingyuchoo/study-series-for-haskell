{-# LANGUAGE OverloadedStrings #-}

import Adapters.Security.Pbkdf2Hasher (pbkdf2Hasher)
import Adapters.Security.UuidTokenIssuer (uuidTokenIssuer)

import Application.Identity.Roles (PasswordHasher (..), TokenIssuer (..))

import Data.Text qualified as T

import Domain.Identity.Credentials (Credential (..), PasswordHash (..), Salt (..))

import Test.Hspec

main :: IO ()
main = hspec $ do
  describe "Pbkdf2Hasher" $ do
    let salt = Salt "random-salt"
        credential = Credential salt (derivePasswordHash pbkdf2Hasher salt "super-secret")

    it "derives a deterministic hex-encoded PBKDF2-SHA256 hash" $ do
      derivePasswordHash pbkdf2Hasher salt "super-secret" `shouldBe` credentialHash credential
      T.length (passwordHashText (credentialHash credential)) `shouldBe` 64

    it "accepts only the original password" $ do
      matchesPassword pbkdf2Hasher credential "super-secret" `shouldBe` True
      matchesPassword pbkdf2Hasher credential "wrong-pass" `shouldBe` False

    it "derives different hashes for different salts" $
      derivePasswordHash pbkdf2Hasher (Salt "other-salt") "super-secret"
        `shouldNotBe` credentialHash credential

  describe "UuidTokenIssuer" $
    it "issues distinct tokens" $ do
      first <- issueToken uuidTokenIssuer
      second <- issueToken uuidTokenIssuer
      first `shouldNotBe` second
