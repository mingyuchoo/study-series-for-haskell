{-# LANGUAGE OverloadedStrings #-}

module Domain.IdentitySpec
  ( spec
  ) where

import Domain.Identity.Credentials
  ( AuthError (..)
  , AuthUser (..)
  , Credential (..)
  , LoginInput (..)
  , PasswordHash (..)
  , RegisterInput (..)
  , Salt (..)
  , StoredCredential (..)
  , normalizeEmail
  , validateLogin
  , validateRegister
  )
import Domain.Identity.Registration
  ( Registration (..)
  , RegistrationEvent (..)
  , advanceRegistration
  , beginRegistration
  )
import Domain.Identity.SignIn
  ( SignIn (..)
  , SignInEvent (..)
  , advanceSignIn
  , beginSignIn
  )
import Domain.SharedKernel (UserId (..))

import Test.Hspec

ada :: AuthUser
ada = AuthUser (UserId 1) "Ada" "ada@example.com"

adaCredential :: StoredCredential
adaCredential = StoredCredential ada (Credential (Salt "salt") (PasswordHash "hash"))

spec :: Spec
spec = do
  describe "Domain.Identity.Credentials" $ do
    it "normalizes emails" $
      normalizeEmail "  Ada@Example.COM " `shouldBe` "ada@example.com"

    it "validates registration input" $ do
      validateRegister (RegisterInput "" "a@b.com" "secret1") `shouldBe` Left EmptyName
      validateRegister (RegisterInput "Ada" "bad-email" "secret1") `shouldBe` Left InvalidEmail
      validateRegister (RegisterInput "Ada" "a@.com" "secret1") `shouldBe` Left InvalidEmail
      validateRegister (RegisterInput "Ada" "a@b.com" "123") `shouldBe` Left WeakPassword
      validateRegister (RegisterInput " Ada " " A@B.com " "secret1")
        `shouldBe` Right (RegisterInput "Ada" "a@b.com" "secret1")

    it "validates login input" $ do
      validateLogin (LoginInput "nope" "pw") `shouldBe` Left InvalidEmail
      validateLogin (LoginInput "a@b.com" "") `shouldBe` Left InvalidCredentials
      validateLogin (LoginInput " A@B.com" "pw") `shouldBe` Right (LoginInput "a@b.com" "pw")

  describe "Domain.Identity.Registration" $ do
    it "rejects invalid input before any account is opened" $
      beginRegistration (RegisterInput "" "a@b.com" "secret1")
        `shouldBe` RegistrationRejected EmptyName

    it "waits for an account with the normalized input" $
      beginRegistration (RegisterInput "Ada" "ADA@example.com" "secret1")
        `shouldBe` AwaitingAccount (RegisterInput "Ada" "ada@example.com" "secret1")

    it "settles as registered once the account is opened" $
      advanceRegistration
        (beginRegistration (RegisterInput "Ada" "ada@example.com" "secret1"))
        (AccountOpened ada)
        `shouldBe` Registered ada

    it "rejects a taken email as a duplicate" $
      advanceRegistration
        (AwaitingAccount (RegisterInput "Ada" "ada@example.com" "secret1"))
        EmailTaken
        `shouldBe` RegistrationRejected DuplicateEmail

    it "ignores events once settled" $ do
      advanceRegistration (Registered ada) EmailTaken `shouldBe` Registered ada
      advanceRegistration (RegistrationRejected WeakPassword) (AccountOpened ada)
        `shouldBe` RegistrationRejected WeakPassword

  describe "Domain.Identity.SignIn" $ do
    let login = LoginInput "ada@example.com" "secret1"

    it "rejects malformed logins immediately" $
      beginSignIn (LoginInput "nope" "secret1") `shouldBe` SignInRejected InvalidEmail

    it "moves from credential lookup to verification to signed in" $ do
      let found = advanceSignIn (beginSignIn login) (CredentialFound adaCredential)
      found `shouldBe` AwaitingVerification login adaCredential
      advanceSignIn found PasswordAccepted `shouldBe` SignedIn ada

    it "rejects unknown accounts and wrong passwords alike" $ do
      advanceSignIn (beginSignIn login) CredentialMissing
        `shouldBe` SignInRejected InvalidCredentials
      advanceSignIn (AwaitingVerification login adaCredential) PasswordRejected
        `shouldBe` SignInRejected InvalidCredentials

    it "ignores events that do not apply to the current state" $ do
      advanceSignIn (beginSignIn login) PasswordAccepted `shouldBe` AwaitingCredential login
      advanceSignIn (SignedIn ada) CredentialMissing `shouldBe` SignedIn ada
