{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.UserDirectory
  ( sqliteUserDirectory
  ) where

import Application.Identity.Roles (UserDirectory (..))

import Data.Maybe (listToMaybe)

import Database.SQLite.Simple
  ( Connection
  , Only (..)
  , changes
  , execute
  , lastInsertRowId
  , query
  , query_
  )
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Identity.User (User (..))
import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

newtype UserRow = UserRow User

instance FromRow UserRow where
  fromRow = fmap UserRow (User . Just . UserId <$> field <*> field)

sqliteUserDirectory :: DbHandle -> UserDirectory
sqliteUserDirectory db =
  UserDirectory
    { storeUser = storeUserIn db
    , findUser = findUserIn db
    , listUsers = listUsersIn db
    , renameUser = renameUserIn db
    , removeUser = removeUserIn db
    }

storeUserIn :: DbHandle -> User -> IO User
storeUserIn db user =
  withWriteConnection db $ \conn -> do
    execute conn "INSERT INTO users (name) VALUES (?)" (Only (userName user))
    newId <- UserId . fromIntegral <$> lastInsertRowId conn
    pure user {userId = Just newId}

findUserIn :: DbHandle -> UserId -> IO (Maybe User)
findUserIn db target =
  withReadConnection db $ \conn -> do
    rows <- query conn "SELECT id, name FROM users WHERE id = ?" (Only (userIdNumber target))
    pure (listToMaybe [user | UserRow user <- rows])

listUsersIn :: DbHandle -> IO [User]
listUsersIn db =
  withReadConnection db $ \conn -> do
    rows <- query_ conn "SELECT id, name FROM users"
    pure [user | UserRow user <- rows]

renameUserIn :: DbHandle -> User -> IO Bool
renameUserIn db user =
  case userId user of
    Nothing -> pure False
    Just target ->
      withWriteConnection db $ \conn -> do
        execute conn "UPDATE users SET name = ? WHERE id = ?" (userName user, userIdNumber target)
        changedAny conn

removeUserIn :: DbHandle -> UserId -> IO Bool
removeUserIn db target =
  withWriteConnection db $ \conn -> do
    execute conn "DELETE FROM users WHERE id = ?" (Only (userIdNumber target))
    changedAny conn

changedAny :: Connection -> IO Bool
changedAny conn = (> 0) <$> changes conn
