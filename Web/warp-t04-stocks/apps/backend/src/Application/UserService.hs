module Application.UserService
  ( UserService (..)
  , mkUserService
  ) where

import Application.Ports (UserRepositoryPort (..))

import Domain.UserModel (User)

data UserService = UserService
  { createUser :: User -> IO User
  , getUser :: Int -> IO (Maybe User)
  , getUsers :: IO [User]
  , updateUser :: User -> IO Bool
  , deleteUser :: Int -> IO Bool
  }

mkUserService :: UserRepositoryPort -> UserService
mkUserService repo =
  UserService
    { createUser = repoCreateUser repo
    , getUser = repoGetUser repo
    , getUsers = repoGetUsers repo
    , updateUser = repoUpdateUser repo
    , deleteUser = repoDeleteUser repo
    }
