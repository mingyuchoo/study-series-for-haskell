{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards   #-}

module Database
  ( User (..)
  , createUser
  , deleteUser
  , getUser
  , getUsers
  , initDB
  , updateUser
  ) where

import Data.Aeson
  ( FromJSON
  , ToJSON
  , object
  , parseJSON
  , toJSON
  , withObject
  , (.!=)
  , (.:)
  , (.:?)
  , (.=)
  )
import Data.Text qualified as T

import Database.SQLite.Simple

import Flow ((<|))

initDB :: IO Connection
initDB = do
  conn <- open "users.db"
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)"
  return conn

data User = User
  { userId   :: Maybe Int
  , userName :: T.Text
  }
  deriving (Show)

instance FromRow User where
  fromRow = User <$> field <*> field

instance ToRow User where
  toRow (User Nothing name)    = toRow (Only name)
  toRow (User (Just id') name) = toRow (id', name)

instance ToJSON User where
  toJSON (User id' name) =
    object
      [ "id" .= id'
      , "name" .= name
      ]

instance FromJSON User where
  parseJSON =
    withObject "User" <| \v ->
      User
        <$> v .:? "id" .!= Nothing
        <*> v .: "name"

createUser :: Connection -> User -> IO User
createUser conn user = do
  execute conn "INSERT INTO users (name) VALUES (?)" (Only (userName user))
  rowId <- lastInsertRowId conn
  let userId' = Just (fromIntegral rowId)
  return <| user {userId = userId'}

getUser :: Connection -> Int -> IO (Maybe User)
getUser conn userId' = do
  results <- query conn "SELECT id, name FROM users WHERE id = ?" (Only userId')
  case results of
    [user] -> return <| Just user
    _      -> return Nothing

getUsers :: Connection -> IO [User]
getUsers conn = query_ conn "SELECT id, name FROM users"

updateUser :: Connection -> User -> IO Bool
updateUser conn User {..} = case userId of
  Just id' -> do
    execute conn "UPDATE users SET name = ? WHERE id = ?" (userName, id')
    rows <- query conn "SELECT changes()" () :: IO [Only Int]
    case rows of
      [Only n] -> return <| n > 0
      _        -> return False
  Nothing -> return False

deleteUser :: Connection -> Int -> IO Bool
deleteUser conn userId' = do
  execute conn "DELETE FROM users WHERE id = ?" (Only userId')
  rows <- query conn "SELECT changes()" () :: IO [Only Int]
  case rows of
    [Only n] -> return <| n > 0
    _        -> return False
