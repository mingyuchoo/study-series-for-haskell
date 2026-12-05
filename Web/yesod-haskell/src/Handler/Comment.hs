{-# LANGUAGE OverloadedStrings #-}

module Handler.Comment
where

import Import
import Service.CommentService

postCommentCreateR :: PostId -> HandlerFor App Html
postCommentCreateR postId = do
  uid <- requireAuthId
  content <- runInputPost $ ireq textField "content"
  _ <- runDB $ createComment content postId uid
  setMessage "댓글이 작성되었습니다."
  redirect (PostDetailR postId)

postCommentDeleteR :: CommentId -> HandlerFor App Html
postCommentDeleteR commentId = do
  uid <- requireAuthId
  mComment <- runDB $ get commentId
  case mComment of
    Nothing -> notFound
    Just comment -> do
      deleted <- runDB $ deleteCommentIfAuthorized commentId uid
      case deleted of
        True -> setMessage "댓글이 삭제되었습니다."
        False -> permissionDenied "댓글을 삭제할 권한이 없습니다."
      redirect (PostDetailR (commentPostId comment))
