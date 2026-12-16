{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}

module Handler.Post
where

import Import
import Service.CommentService (getCommentsByPostId)
import Service.PostService

getPostListR :: HandlerFor App Html
getPostListR = do
  posts <- runDB getAllPosts
  authors <- runDB $ mapM (\(Entity _ p) -> get (postAuthorId p)) posts
  let indexedPosts = zip ([1 ..] :: [Int]) (zip posts authors)
      postCount = length posts
  defaultLayout $ do
    setTitle "포스트 목록"
    toWidget $(hamletFile "templates/post/list.hamlet")

getPostNewR :: HandlerFor App Html
getPostNewR = do
  _ <- requireAuthId
  let mPost = Nothing :: Maybe Post
      cancelRoute = PostListR
  defaultLayout $ do
    setTitle "새 포스트 작성"
    toWidget $(hamletFile "templates/post/form.hamlet")

postPostNewR :: HandlerFor App Html
postPostNewR = do
  uid <- requireAuthId
  title <- runInputPost $ ireq textField "title"
  content <- runInputPost $ ireq textField "content"
  postId <- runDB $ createPost title content uid
  setMessage "포스트가 작성되었습니다."
  redirect (PostDetailR postId)

getPostDetailR :: PostId -> HandlerFor App Html
getPostDetailR postId = do
  mPost <- runDB $ getPostById postId
  case mPost of
    Nothing -> notFound
    Just post -> do
      author <- runDB $ get (postAuthorId post)
      comments <- runDB $ getCommentsByPostId postId
      commentAuthors <- runDB $ mapM (\(Entity _ c) -> get (commentAuthorId c)) comments
      let commentsWithAuthors = zip comments commentAuthors
      mCurrentUserId <- maybeAuthId
      defaultLayout $ do
        setTitle (toHtml $ postTitle post)
        toWidget $(hamletFile "templates/post/detail.hamlet")

getPostEditR :: PostId -> HandlerFor App Html
getPostEditR postId = do
  uid <- requireAuthId
  mResult <- runDB $ getPostById postId
  case mResult of
    Nothing -> notFound
    Just post
      | postAuthorId post /= uid -> permissionDenied "본인의 포스트만 수정할 수 있습니다."
      | otherwise -> do
          let mPost = Just post
              cancelRoute = PostDetailR postId
          defaultLayout $ do
            setTitle "포스트 수정"
            toWidget $(hamletFile "templates/post/form.hamlet")

postPostEditR :: PostId -> HandlerFor App Html
postPostEditR postId = do
  uid <- requireAuthId
  mPost <- runDB $ getPostById postId
  case mPost of
    Nothing -> notFound
    Just post
      | postAuthorId post /= uid -> permissionDenied "본인의 포스트만 수정할 수 있습니다."
      | otherwise -> do
          title <- runInputPost $ ireq textField "title"
          content <- runInputPost $ ireq textField "content"
          runDB $ updatePost postId title content
          setMessage "포스트가 수정되었습니다."
          redirect (PostDetailR postId)

postPostDeleteR :: PostId -> HandlerFor App Html
postPostDeleteR postId = do
  uid <- requireAuthId
  mPost <- runDB $ getPostById postId
  case mPost of
    Nothing -> notFound
    Just post
      | postAuthorId post /= uid -> permissionDenied "본인의 포스트만 삭제할 수 있습니다."
      | otherwise -> do
          runDB $ deletePostWithComments postId
          setMessage "포스트가 삭제되었습니다."
          redirect PostListR
