module Blog.Post
  ( Post (..)
  , PostView (..)
  , NewPost (..)
  , PostStore (..)
  ) where

import Data.Text (Text)
import Data.Time (UTCTime)

data Post = Post
  { postId        :: Int
  , postTitle     :: Text
  , postBody      :: Text
  , postCreatedAt :: UTCTime
  , postAuthorId  :: Int
  }
  deriving stock (Show, Eq)

data PostView = PostView
  { pvPost       :: Post
  , pvAuthorName :: Text
  }
  deriving stock (Show, Eq)

data NewPost = NewPost
  { newPostTitle :: Text
  , newPostBody  :: Text
  }
  deriving stock (Show, Eq)

data PostStore = PostStore
  { storeList         :: Int -> Int -> IO [PostView]
  , storeListByAuthor :: Int -> IO [PostView]
  , storeGet          :: Int -> IO (Maybe PostView)
  , storeInsert       :: Int -> NewPost -> IO Post
  , storeUpdate       :: Int -> NewPost -> IO (Maybe Post)
  , storeDelete       :: Int -> IO Bool
  }
