module Application.UserService
  ( UserService (..)
  , mkUserService
  ) where

import Adapters.Repository.UserRepositoryAdapter qualified as Repo

import Database.SQLite.Simple (Connection)

import Domain.UserModel (User)

data UserService = UserService
  { createUser :: User -> IO User
  , getUser    :: Int -> IO (Maybe User)
  , getUsers   :: IO [User]
  , updateUser :: User -> IO Bool
  , deleteUser :: Int -> IO Bool
  }

mkUserService :: Connection -> UserService
mkUserService conn =
  UserService
    { createUser = Repo.createUser conn
    , getUser = Repo.getUser conn
    , getUsers = Repo.getUsers conn
    , updateUser = Repo.updateUser conn
    , deleteUser = Repo.deleteUser conn
    }
