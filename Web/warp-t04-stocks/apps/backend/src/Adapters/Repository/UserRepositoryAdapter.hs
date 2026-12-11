{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module Adapters.Repository.UserRepositoryAdapter
  ( mkUserRepositoryPort
  ) where

import Application.Ports (UserRepositoryPort (..))

import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute, query, query_)
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.UserModel (User (..))

import Flow ((<|))

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

data UserRow = UserRow
  { rowUserId :: !Int
  , rowUserName :: !T.Text
  }

instance FromRow UserRow where
  fromRow = UserRow <$> field <*> field

toDomain :: UserRow -> User
toDomain UserRow {..} =
  User
    { userId = Just rowUserId
    , userName = rowUserName
    }

mkUserRepositoryPort :: DbHandle -> UserRepositoryPort
mkUserRepositoryPort db =
  UserRepositoryPort
    { repoCreateUser = createUser db
    , repoGetUser = getUser db
    , repoGetUsers = getUsers db
    , repoUpdateUser = updateUser db
    , repoDeleteUser = deleteUser db
    }

createUser :: DbHandle -> User -> IO User
createUser db user =
  withWriteConnection db $ \conn -> do
    execute conn "INSERT INTO users (name) VALUES (?)" (Only (userName user))
    rows <- query conn "SELECT last_insert_rowid()" () :: IO [Only Integer]
    let newId = case rows of
          [Only n] -> fromIntegral n :: Int
          _ -> 0
    pure <| user {userId = Just newId}

getUser :: DbHandle -> Int -> IO (Maybe User)
getUser db uid =
  withReadConnection db $ \conn -> do
    results <- query conn "SELECT id, name FROM users WHERE id = ?" (Only uid) :: IO [UserRow]
    case results of
      [u] -> pure <| Just (toDomain u)
      _ -> pure Nothing

getUsers :: DbHandle -> IO [User]
getUsers db =
  withReadConnection db $ \conn -> do
    rows <- query_ conn "SELECT id, name FROM users" :: IO [UserRow]
    pure (map toDomain rows)

updateUser :: DbHandle -> User -> IO Bool
updateUser db User {..} =
  case userId of
    Just i ->
      withWriteConnection db $ \conn -> do
        execute conn "UPDATE users SET name = ? WHERE id = ?" (userName, i)
        [Only (n :: Int)] <- query conn "SELECT changes()" ()
        pure <| n > 0
    Nothing -> pure False

deleteUser :: DbHandle -> Int -> IO Bool
deleteUser db uid =
  withWriteConnection db $ \conn -> do
    execute conn "DELETE FROM users WHERE id = ?" (Only uid)
    [Only (n :: Int)] <- query conn "SELECT changes()" ()
    pure <| n > 0
