{-# LANGUAGE OverloadedStrings #-}

module Adapters.Repository.AuthRepositoryAdapter
  ( mkAuthRepositoryPort
  ) where

import Application.Ports (AuthRepositoryPort (..))

import Control.Exception (try)

import Data.Text qualified as T

import Database.SQLite.Simple
  ( Error (ErrorConstraint)
  , Only (..)
  , SQLError (sqlError)
  , execute
  , query
  , withTransaction
  )
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Auth (AuthUser (..))

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

data CredentialRow = CredentialRow
  { credUserId :: !Int
  , credUserName :: !T.Text
  , credEmail :: !T.Text
  , credSalt :: !T.Text
  , credHash :: !T.Text
  }

instance FromRow CredentialRow where
  fromRow = CredentialRow <$> field <*> field <*> field <*> field <*> field

data AuthUserRow = AuthUserRow
  { auId :: !Int
  , auName :: !T.Text
  , auEmail :: !T.Text
  }

instance FromRow AuthUserRow where
  fromRow = AuthUserRow <$> field <*> field <*> field

mkAuthRepositoryPort :: DbHandle -> AuthRepositoryPort
mkAuthRepositoryPort db =
  AuthRepositoryPort
    { repoCreateAuthAccount = createAuthAccount db
    , repoFindCredentialsByEmail = findCredentialsByEmail db
    , repoCreateAuthSession = createAuthSession db
    , repoFindUserByToken = findUserByToken db
    , repoDeleteAuthSession = deleteAuthSession db
    }

createAuthAccount
  :: DbHandle
  -> T.Text
  -> T.Text
  -> T.Text
  -> T.Text
  -> T.Text
  -> IO (Either () AuthUser)
createAuthAccount db name email salt hash createdAt =
  withWriteConnection db $ \conn -> do
    result <-
      try $
        withTransaction conn $ do
          execute conn "INSERT INTO users (name) VALUES (?)" (Only name)
          rows <- query conn "SELECT last_insert_rowid()" () :: IO [Only Integer]
          let uid = case rows of
                [Only n] -> fromIntegral n :: Int
                _ -> 0
          execute
            conn
            "INSERT INTO user_credentials (user_id, email, password_salt, password_hash, created_at) VALUES (?, ?, ?, ?, ?)"
            (uid, email, salt, hash, createdAt)
          pure
            AuthUser
              { authUserId = uid
              , authUserName = name
              , authUserEmail = email
              }
    case result of
      Right user -> pure (Right user)
      Left (err :: SQLError)
        | sqlError err == ErrorConstraint -> pure (Left ())
        | otherwise -> ioError (userError (show err))

findCredentialsByEmail :: DbHandle -> T.Text -> IO (Maybe (AuthUser, T.Text, T.Text))
findCredentialsByEmail db email =
  withReadConnection db $ \conn -> do
    rows <-
      query
        conn
        "SELECT u.id, u.name, c.email, c.password_salt, c.password_hash \
        \FROM user_credentials c \
        \JOIN users u ON u.id = c.user_id \
        \WHERE c.email = ?"
        (Only email)
        :: IO [CredentialRow]
    case rows of
      [r] ->
        pure $
          Just
            ( AuthUser
                { authUserId = credUserId r
                , authUserName = credUserName r
                , authUserEmail = credEmail r
                }
            , credSalt r
            , credHash r
            )
      _ -> pure Nothing

createAuthSession :: DbHandle -> T.Text -> Int -> T.Text -> IO ()
createAuthSession db token uid createdAt =
  withWriteConnection db $ \conn ->
    execute
      conn
      "INSERT INTO auth_sessions (token, user_id, created_at) VALUES (?, ?, ?)"
      (token, uid, createdAt)

findUserByToken :: DbHandle -> T.Text -> IO (Maybe AuthUser)
findUserByToken db token =
  withReadConnection db $ \conn -> do
    rows <-
      query
        conn
        "SELECT u.id, u.name, c.email \
        \FROM auth_sessions s \
        \JOIN users u ON u.id = s.user_id \
        \JOIN user_credentials c ON c.user_id = u.id \
        \WHERE s.token = ?"
        (Only token)
        :: IO [AuthUserRow]
    case rows of
      [r] ->
        pure $
          Just
            AuthUser
              { authUserId = auId r
              , authUserName = auName r
              , authUserEmail = auEmail r
              }
      _ -> pure Nothing

deleteAuthSession :: DbHandle -> T.Text -> IO ()
deleteAuthSession db token =
  withWriteConnection db $ \conn ->
    execute conn "DELETE FROM auth_sessions WHERE token = ?" (Only token)
