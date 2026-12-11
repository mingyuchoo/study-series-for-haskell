{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.IdentityStore
  ( sqliteAccountRegistry
  , sqliteSessionRegistry
  ) where

import Application.Identity.Roles
  ( AccountConflict (..)
  , AccountRegistry (..)
  , SessionRegistry (..)
  )

import Control.Exception (throwIO, try)

import Data.Maybe (listToMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple
  ( Connection
  , Error (ErrorConstraint)
  , Only (..)
  , SQLError (sqlError)
  , execute
  , lastInsertRowId
  , query
  , withTransaction
  )
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Identity.Credentials
  ( AuthUser (..)
  , Credential (..)
  , NewAccount (..)
  , PasswordHash (..)
  , Salt (..)
  , SessionToken (..)
  , StoredCredential (..)
  )
import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

newtype AuthUserRow = AuthUserRow AuthUser

instance FromRow AuthUserRow where
  fromRow = fmap AuthUserRow (AuthUser . UserId <$> field <*> field <*> field)

newtype CredentialRow = CredentialRow StoredCredential

instance FromRow CredentialRow where
  fromRow = do
    AuthUserRow user <- fromRow
    credential <- Credential . Salt <$> field <*> (PasswordHash <$> field)
    pure (CredentialRow (StoredCredential user credential))

sqliteAccountRegistry :: DbHandle -> AccountRegistry
sqliteAccountRegistry db =
  AccountRegistry
    { openAccount = openAccountIn db
    , findCredential = findCredentialIn db
    }

sqliteSessionRegistry :: DbHandle -> SessionRegistry
sqliteSessionRegistry db =
  SessionRegistry
    { openSession = openSessionIn db
    , resolveSession = resolveSessionIn db
    , closeSession = closeSessionIn db
    }

openAccountIn :: DbHandle -> NewAccount -> IO (Either AccountConflict AuthUser)
openAccountIn db account =
  withWriteConnection db $ \conn -> do
    outcome <- try (withTransaction conn (insertAccount conn account))
    case outcome of
      Right user -> pure (Right user)
      Left err
        | sqlError err == ErrorConstraint -> pure (Left EmailAlreadyRegistered)
        | otherwise -> throwIO err

insertAccount :: Connection -> NewAccount -> IO AuthUser
insertAccount conn account = do
  execute conn "INSERT INTO users (name) VALUES (?)" (Only (newAccountName account))
  userId <- UserId . fromIntegral <$> lastInsertRowId conn
  let credential = newAccountCredential account
  execute
    conn
    "INSERT INTO user_credentials (user_id, email, password_salt, password_hash, created_at) \
    \VALUES (?, ?, ?, ?, ?)"
    ( userIdNumber userId
    , newAccountEmail account
    , saltText (credentialSalt credential)
    , passwordHashText (credentialHash credential)
    , newAccountOpenedAt account
    )
  pure
    AuthUser
      { authUserId = userId
      , authUserName = newAccountName account
      , authUserEmail = newAccountEmail account
      }

findCredentialIn :: DbHandle -> T.Text -> IO (Maybe StoredCredential)
findCredentialIn db email =
  withReadConnection db $ \conn -> do
    rows <-
      query
        conn
        "SELECT u.id, u.name, c.email, c.password_salt, c.password_hash \
        \FROM user_credentials c \
        \JOIN users u ON u.id = c.user_id \
        \WHERE c.email = ?"
        (Only email)
    pure (listToMaybe [credential | CredentialRow credential <- rows])

openSessionIn :: DbHandle -> SessionToken -> UserId -> T.Text -> IO ()
openSessionIn db token userId openedAt =
  withWriteConnection db $ \conn ->
    execute
      conn
      "INSERT INTO auth_sessions (token, user_id, created_at) VALUES (?, ?, ?)"
      (sessionTokenText token, userIdNumber userId, openedAt)

resolveSessionIn :: DbHandle -> SessionToken -> IO (Maybe AuthUser)
resolveSessionIn db token =
  withReadConnection db $ \conn -> do
    rows <-
      query
        conn
        "SELECT u.id, u.name, c.email \
        \FROM auth_sessions s \
        \JOIN users u ON u.id = s.user_id \
        \JOIN user_credentials c ON c.user_id = u.id \
        \WHERE s.token = ?"
        (Only (sessionTokenText token))
    pure (listToMaybe [user | AuthUserRow user <- rows])

closeSessionIn :: DbHandle -> SessionToken -> IO ()
closeSessionIn db token =
  withWriteConnection db $ \conn ->
    execute conn "DELETE FROM auth_sessions WHERE token = ?" (Only (sessionTokenText token))
