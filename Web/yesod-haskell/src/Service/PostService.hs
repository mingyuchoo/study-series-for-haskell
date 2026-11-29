module Service.PostService
  where

import Import

getAllPosts :: SqlPersistT (HandlerFor App) [Entity Post]
getAllPosts = selectList [] [Desc PostCreatedAt]

getPostById :: PostId -> SqlPersistT (HandlerFor App) (Maybe Post)
getPostById = get

createPost :: Text -> Text -> UserId -> SqlPersistT (HandlerFor App) PostId
createPost title content authorId = do
  now <- liftIO getCurrentTime
  insert $ Post title content authorId now now

updatePost :: PostId -> Text -> Text -> SqlPersistT (HandlerFor App) ()
updatePost postId title content = do
  now <- liftIO getCurrentTime
  update
    postId
    [ PostTitle =. title
    , PostContent =. content
    , PostUpdatedAt =. now
    ]

deletePostWithComments :: PostId -> SqlPersistT (HandlerFor App) ()
deletePostWithComments postId = do
  deleteWhere [CommentPostId ==. postId]
  delete postId
