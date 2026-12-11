{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.UserDirectory
  ( sqliteUserDirectory
  ) where

import Application.Identity.Roles (UserDirectory (..))

import Data.Foldable (traverse_)
import Data.Maybe (listToMaybe)

import Database.SQLite.Simple
  ( Connection
  , Only (..)
  , changes
  , execute
  , lastInsertRowId
  , query
  , query_
  , withTransaction
  )
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Identity.User (User (..))
import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )
import Infrastructure.Database.MarketShards (MarketShards, withShardWriteConnection)

newtype UserRow = UserRow User

instance FromRow UserRow where
  fromRow = fmap UserRow (User . Just . UserId <$> field <*> field)

sqliteUserDirectory :: DbHandle -> MarketShards -> UserDirectory
sqliteUserDirectory db shards =
  UserDirectory
    { storeUser = storeUserIn db
    , findUser = findUserIn db
    , listUsers = listUsersIn db
    , renameUser = renameUserIn db
    , removeUser = removeUserIn db shards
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

removeUserIn :: DbHandle -> MarketShards -> UserId -> IO Bool
removeUserIn db shards target =
  withWriteConnection db $ \conn -> withTransaction conn $ do
    owned <-
      query conn "SELECT id FROM markets WHERE owner_user_id = ?" (Only (userIdNumber target))
    execute conn "DELETE FROM users WHERE id = ?" (Only (userIdNumber target))
    removed <- changedAny conn
    traverse_ (purgeMarketData shards . fromOnly) owned
    pure removed

purgeMarketData :: MarketShards -> Int -> IO ()
purgeMarketData shards marketKey =
  withShardWriteConnection shards marketKey $ \conn ->
    execute conn "DELETE FROM market_state WHERE market_id = ?" (Only marketKey)

changedAny :: Connection -> IO Bool
changedAny conn = (> 0) <$> changes conn
