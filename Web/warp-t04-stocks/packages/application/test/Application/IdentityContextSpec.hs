{-# LANGUAGE OverloadedStrings #-}

module Application.IdentityContextSpec
  ( spec
  ) where

import Application.Clock (Clock (..))
import Application.Identity.Authentication
  ( AuthService (..)
  , AuthenticationRoles (..)
  , mkAuthService
  )
import Application.Identity.Roles
  ( AccountConflict (..)
  , AccountRegistry (..)
  , PasswordHasher (..)
  , SessionRegistry (..)
  , TokenIssuer (..)
  )

import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Text qualified as T

import Domain.Identity.Credentials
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
  )
import Domain.SharedKernel (UserId (..))

import Test.Hspec

data IdentityWorld = IdentityWorld
  { worldAccounts :: IORef [StoredCredential]
  , worldService :: AuthService
  }

newIdentityWorld :: IO IdentityWorld
newIdentityWorld = do
  accounts <- newIORef []
  sessions <- newIORef []
  counter <- newIORef (0 :: Int)
  let roles =
        AuthenticationRoles
          { accountRegistry = inMemoryAccounts accounts
          , sessionRegistry = inMemorySessions accounts sessions
          , passwordHasher = reversingHasher
          , tokenIssuer = TokenIssuer (countingToken counter)
          , authClock = Clock (pure "2026-12-12T00:00:00Z")
          }
  pure (IdentityWorld accounts (mkAuthService roles))

countingToken :: IORef Int -> IO T.Text
countingToken counter = do
  n <- atomicModifyIORef' counter (\c -> (c + 1, c + 1))
  pure ("token-" <> T.pack (show n))

reversingHasher :: PasswordHasher
reversingHasher =
  PasswordHasher
    { derivePasswordHash = derive
    , matchesPassword = \credential candidate ->
        derive (credentialSalt credential) candidate == credentialHash credential
    }
  where
    derive (Salt salt) password = PasswordHash (salt <> ":" <> T.reverse password)

inMemoryAccounts :: IORef [StoredCredential] -> AccountRegistry
inMemoryAccounts accounts =
  AccountRegistry
    { openAccount = \account -> do
        existing <- readIORef accounts
        case any ((== newAccountEmail account) . authUserEmail . storedUser) existing of
          True -> pure (Left EmailAlreadyRegistered)
          False -> do
            let user =
                  AuthUser
                    { authUserId = UserId (length existing + 1)
                    , authUserName = newAccountName account
                    , authUserEmail = newAccountEmail account
                    }
            modifyIORef' accounts (StoredCredential user (newAccountCredential account) :)
            pure (Right user)
    , findCredential = \email ->
        lookup email . map (\c -> (authUserEmail (storedUser c), c)) <$> readIORef accounts
    }

inMemorySessions
  :: IORef [StoredCredential] -> IORef [(SessionToken, UserId)] -> SessionRegistry
inMemorySessions accounts sessions =
  SessionRegistry
    { openSession = \token userId _ -> modifyIORef' sessions ((token, userId) :)
    , resolveSession = \token -> do
        owner <- lookup token <$> readIORef sessions
        users <- map storedUser <$> readIORef accounts
        pure (owner >>= \userId -> lookup userId [(authUserId user, user) | user <- users])
    , closeSession = \token -> modifyIORef' sessions (filter ((/= token) . fst))
    }

register :: IdentityWorld -> T.Text -> IO (Either AuthError (AuthUser, SessionToken))
register world email = registerUser (worldService world) (RegisterInput "Ada" email "secret123")

spec :: Spec
spec = describe "Authentication context (fake roles)" $ do
  it "opens an account with a hashed credential and starts a session" $ do
    world <- newIdentityWorld
    outcome <- register world " ADA@example.com "
    case outcome of
      Left err -> expectationFailure (show err)
      Right (user, token) -> do
        authUserEmail user `shouldBe` "ada@example.com"
        token `shouldBe` SessionToken "token-2"
        stored <- readIORef (worldAccounts world)
        map (credentialHash . storedSecret) stored `shouldBe` [PasswordHash "token-1:321terces"]
        fmap authUserId <$> authenticateToken (worldService world) token
          `shouldReturn` Just (authUserId user)

  it "rejects invalid input without touching the registry" $ do
    world <- newIdentityWorld
    registerUser (worldService world) (RegisterInput "Ada" "ada@example.com" "123")
      >>= (`shouldBe` Left WeakPassword) . fmap fst
    readIORef (worldAccounts world) `shouldReturn` []

  it "reports a duplicate email" $ do
    world <- newIdentityWorld
    _ <- register world "ada@example.com"
    fmap fst <$> register world "ada@example.com" `shouldReturn` Left DuplicateEmail

  it "signs in only with the right password and ends sessions on logout" $ do
    world <- newIdentityWorld
    _ <- register world "ada@example.com"
    let service = worldService world
    fmap fst <$> loginUser service (LoginInput "ada@example.com" "wrong")
      `shouldReturn` Left InvalidCredentials
    fmap fst <$> loginUser service (LoginInput "bob@example.com" "secret123")
      `shouldReturn` Left InvalidCredentials
    signedIn <- loginUser service (LoginInput "Ada@Example.com" "secret123")
    case signedIn of
      Left err -> expectationFailure (show err)
      Right (_, token) -> do
        authenticateToken service token >>= (`shouldSatisfy` (not . null))
        logoutToken service token
        authenticateToken service token `shouldReturn` Nothing
