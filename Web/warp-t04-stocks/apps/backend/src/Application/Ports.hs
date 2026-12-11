module Application.Ports
  ( AuthRepositoryPort (..)
  , OrderRepositoryPort (..)
  , UserRepositoryPort (..)
  ) where

import Data.Text qualified as T

import Domain.Auth (AuthUser)
import Domain.Order (OrderRecord)
import Domain.UserModel (User)

data UserRepositoryPort = UserRepositoryPort
  { repoCreateUser :: User -> IO User
  , repoGetUser :: Int -> IO (Maybe User)
  , repoGetUsers :: IO [User]
  , repoUpdateUser :: User -> IO Bool
  , repoDeleteUser :: Int -> IO Bool
  }

data AuthRepositoryPort = AuthRepositoryPort
  { repoCreateAuthAccount
      :: T.Text -> T.Text -> T.Text -> T.Text -> T.Text -> IO (Either () AuthUser)
  , repoFindCredentialsByEmail :: T.Text -> IO (Maybe (AuthUser, T.Text, T.Text))
  , repoCreateAuthSession :: T.Text -> Int -> T.Text -> IO ()
  , repoFindUserByToken :: T.Text -> IO (Maybe AuthUser)
  , repoDeleteAuthSession :: T.Text -> IO ()
  }

data OrderRepositoryPort = OrderRepositoryPort
  { repoInsertOrder :: OrderRecord -> IO OrderRecord
  , repoListOrders :: Maybe Int -> Int -> IO [OrderRecord]
  }
