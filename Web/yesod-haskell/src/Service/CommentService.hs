module Service.CommentService
where

import Import

getCommentsByPostId :: PostId -> SqlPersistT (HandlerFor App) [Entity Comment]
getCommentsByPostId postId =
  selectList [CommentPostId ==. postId] [Desc CommentCreatedAt]

createComment :: Text -> PostId -> UserId -> SqlPersistT (HandlerFor App) CommentId
createComment content postId authorId = do
  now <- liftIO getCurrentTime
  insert $ Comment content postId authorId now

deleteCommentIfAuthorized :: CommentId -> UserId -> SqlPersistT (HandlerFor App) Bool
deleteCommentIfAuthorized commentId currentUserId = do
  mComment <- get commentId
  case mComment of
    Nothing -> return False
    Just comment -> do
      mPost <- get (commentPostId comment)
      let isCommentAuthor = commentAuthorId comment == currentUserId
          isPostAuthor = maybe False (\p -> postAuthorId p == currentUserId) mPost
      case isCommentAuthor || isPostAuthor of
        True -> do
          delete commentId
          return True
        False -> return False
