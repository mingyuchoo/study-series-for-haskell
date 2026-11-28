module Blog.User
  ( User (..)
  , NewUser (..)
  , UserError (..)
  , UserStore (..)
  , Theme (..)
  , renderTheme
  , parseTheme
  ) where

import Data.Text (Text)
import Data.Time (UTCTime)

data Theme = Light | Dark
  deriving stock (Show, Eq)

renderTheme :: Theme -> Text
renderTheme Light = "light"
renderTheme Dark  = "dark"

parseTheme :: Text -> Theme
parseTheme "dark" = Dark
parseTheme _      = Light

data User = User
  { userId           :: Int
  , userEmail        :: Text
  , userName         :: Text
  , userBio          :: Text
  , userPasswordHash :: Text
  , userCreatedAt    :: UTCTime
  , userTheme        :: Theme
  }
  deriving stock (Show, Eq)

data NewUser = NewUser
  { newUserEmail        :: Text
  , newUserName         :: Text
  , newUserPasswordHash :: Text
  }
  deriving stock (Show, Eq)

data UserError
               = EmailTaken
               | OtherUserError Text
  deriving stock (Show, Eq)

data UserStore = UserStore
  { userInsert         :: NewUser -> IO (Either UserError User)
  , userByEmail        :: Text -> IO (Maybe User)
  , userById           :: Int -> IO (Maybe User)
  , userUpdateProfile  :: Int -> Text -> Text -> IO (Maybe User)
  , userUpdatePassword :: Int -> Text -> IO (Maybe User)
  , userUpdateTheme    :: Int -> Theme -> IO (Maybe User)
  }
