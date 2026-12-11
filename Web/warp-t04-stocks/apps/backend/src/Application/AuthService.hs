module Application.AuthService
  ( AuthService (..)
  , mkAuthService
  ) where

import Application.Ports (AuthRepositoryPort (..))

import Data.Text qualified as T

import Domain.Auth
  ( AuthError (..)
  , AuthUser (..)
  , LoginInput (..)
  , RegisterInput (..)
  , hashPassword
  , validateLogin
  , validateRegister
  , verifyPassword
  )

data AuthService = AuthService
  { registerUser :: RegisterInput -> IO (Either AuthError (AuthUser, T.Text))
  , loginUser :: LoginInput -> IO (Either AuthError (AuthUser, T.Text))
  , authenticateToken :: T.Text -> IO (Maybe AuthUser)
  , logoutToken :: T.Text -> IO ()
  }

mkAuthService :: AuthRepositoryPort -> IO T.Text -> IO T.Text -> AuthService
mkAuthService repo nextToken nowIso =
  AuthService
    { registerUser = handleRegister
    , loginUser = handleLogin
    , authenticateToken = repoFindUserByToken repo
    , logoutToken = repoDeleteAuthSession repo
    }
  where
    handleRegister rawInput =
      case validateRegister rawInput of
        Left err -> pure (Left err)
        Right valid -> do
          salt <- nextToken
          token <- nextToken
          ts <- nowIso
          let !hashed = hashPassword salt (registerPassword valid)
          created <-
            repoCreateAuthAccount
              repo
              (registerName valid)
              (registerEmail valid)
              salt
              hashed
              ts
          case created of
            Left () -> pure (Left DuplicateEmail)
            Right user -> do
              repoCreateAuthSession repo token (authUserId user) ts
              pure (Right (user, token))

    handleLogin rawInput =
      case validateLogin rawInput of
        Left err -> pure (Left err)
        Right valid -> do
          mCred <- repoFindCredentialsByEmail repo (loginEmail valid)
          case mCred of
            Nothing -> pure (Left InvalidCredentials)
            Just (user, salt, storedHash) ->
              case verifyPassword salt storedHash (loginPassword valid) of
                False -> pure (Left InvalidCredentials)
                True -> do
                  token <- nextToken
                  ts <- nowIso
                  repoCreateAuthSession repo token (authUserId user) ts
                  pure (Right (user, token))
