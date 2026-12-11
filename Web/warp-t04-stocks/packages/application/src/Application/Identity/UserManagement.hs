module Application.Identity.UserManagement
  ( UserService (..)
  , mkUserService
  ) where

import Application.Identity.Roles (UserDirectory (..))

import Domain.Identity.User (User)
import Domain.SharedKernel (UserId)

data UserService = UserService
  { createUser :: User -> IO User
  , getUser :: UserId -> IO (Maybe User)
  , getUsers :: IO [User]
  , updateUser :: User -> IO Bool
  , deleteUser :: UserId -> IO Bool
  }

mkUserService :: UserDirectory -> UserService
mkUserService directory =
  UserService
    { createUser = storeUser directory
    , getUser = findUser directory
    , getUsers = listUsers directory
    , updateUser = renameUser directory
    , deleteUser = removeUser directory
    }
