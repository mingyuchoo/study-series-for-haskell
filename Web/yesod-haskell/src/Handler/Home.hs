{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}

module Handler.Home
where

import Import

getHomeR :: HandlerFor App Html
getHomeR = do
  posts <- runDB $ selectList [] [Desc PostCreatedAt, LimitTo 10]
  authors <- runDB $ mapM (\(Entity _ p) -> get (postAuthorId p)) posts
  let postsWithAuthors = zip posts authors
      (mFeaturedPost, gridPosts) = case postsWithAuthors of
        [] -> (Nothing, [])
        (firstPost : restPosts) -> (Just firstPost, zip ([2 ..] :: [Int]) restPosts)
  defaultLayout $ do
    setTitle "홈"
    toWidget $(hamletFile "templates/home.hamlet")
