{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes       #-}
{-# LANGUAGE TemplateHaskell   #-}

module Handler.Home
  where

import Import

getHomeR :: HandlerFor App Html
getHomeR = do
  posts <- runDB $ selectList [] [Desc PostCreatedAt, LimitTo 10]
  authors <- runDB $ mapM (\(Entity _ p) -> get (postAuthorId p)) posts
  let postsWithAuthors = zip posts authors
  defaultLayout $ do
    setTitle "블로그 홈"
    toWidget $(hamletFile "templates/home.hamlet")
