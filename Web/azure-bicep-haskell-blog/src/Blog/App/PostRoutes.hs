{-# LANGUAGE DataKinds #-}

module Blog.App.PostRoutes
  ( postRoutes
  ) where

import Control.Monad.IO.Class (liftIO)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Network.HTTP.Types.Status (badRequest400)
import Web.Scotty
  ( ActionM
  , ScottyM
  , formParam
  , formParamMaybe
  , get
  , pathParam
  , post
  , queryParamMaybe
  , redirect
  , status
  )

import Blog.App.Common
  ( Env (..)
  , currentViewer
  , forbiddenView
  , notFoundView
  , renderView
  , viewerOf
  , withAuth
  )
import Blog.Auth (AuthUser, authedUser)
import Blog.Keys (AppKeys (..))
import Blog.Org (renderOrgFragment)
import Blog.Post (NewPost (..), Post (..), PostStore (..), PostView (..))
import Blog.Publish
  ( Article
  , PostTarget (..)
  , Stage (..)
  , Token (..)
  , articleBody
  , articleTitle
  , mkDraft
  , signDraft
  , verifyPreviewed
  )
import Blog.Routes qualified as R
import Blog.User (User (..))
import Blog.View (renderEditForm, renderIndex, renderNewForm, renderPost, renderPreview)

postRoutes :: Env -> ScottyM ()
postRoutes env = do
  get R.home $ do
    viewer <- currentViewer env
    page <- currentPage
    rows <- liftIO (storeList (envPosts env) (pageSize + 1) ((page - 1) * pageSize))
    let hasNext = length rows > pageSize
    renderView (renderIndex viewer (take pageSize rows) page hasNext)

  get R.postsNew $ withAuth env $ \user ->
    renderView (renderNewForm (viewerOf user) "" "")

  post R.previewFragment $ do
    body <- formParam "body"
    renderView (renderOrgFragment body)

  post R.postsPreview $ withAuth env $ \user -> do
    (title, body) <- formTitleBody
    previewResponse env user NewTarget title body

  post R.postsDraft $ withAuth env $ \user -> do
    (title, body) <- formTitleBody
    renderView (renderNewForm (viewerOf user) title body)

  post R.postsCollection $ withAuth env $ \user -> do
    (title, body) <- formTitleBody
    withPreviewed env user NewTarget title body $ \previewed -> do
      created <- liftIO (publishPost env user previewed)
      redirect (R.postPath (postId created))


  get R.postEditPattern $ withAuth env $ \user -> do
    pid <- pathParam "id"
    withOwnedPost env user pid $ \p ->
      renderView (renderEditForm (viewerOf user) (postId p) (postTitle p) (postBody p))

  post R.postPreviewPattern $ withAuth env $ \user -> do
    pid <- pathParam "id"
    withOwnedPost env user pid $ \_p -> do
      (title, body) <- formTitleBody
      previewResponse env user (EditTarget pid) title body

  post R.postDraftPattern $ withAuth env $ \user -> do
    pid <- pathParam "id"
    withOwnedPost env user pid $ \_p -> do
      (title, body) <- formTitleBody
      renderView (renderEditForm (viewerOf user) pid title body)

  post R.postEditPattern $ withAuth env $ \user -> do
    pid <- pathParam "id"
    withOwnedPost env user pid $ \_p -> do
      (title, body) <- formTitleBody
      withPreviewed env user (EditTarget pid) title body $ \previewed -> do
        mPost <- liftIO (publishUpdate env pid previewed)
        maybe (notFoundView (viewerOf user)) (const (redirect (R.postPath pid))) mPost

  post R.postDeletePattern $ withAuth env $ \user -> do
    pid <- pathParam "id"
    withOwnedPost env user pid $ \_p -> do
      _ <- liftIO (storeDelete (envPosts env) pid)
      redirect R.home

  get R.postByIdPattern $ do
    viewer <- currentViewer env
    pid <- pathParam "id"
    mPost <- liftIO (storeGet (envPosts env) pid)
    case mPost of
      Just p  -> renderView (renderPost viewer p)
      Nothing -> notFoundView viewer

pageSize :: Int
pageSize = 20

currentPage :: ActionM Int
currentPage = do
  mp <- queryParamMaybe "page"
  pure (max 1 (fromMaybe 1 mp))

withOwnedPost :: Env -> AuthUser -> Int -> (Post -> ActionM ()) -> ActionM ()
withOwnedPost env user pid act = do
  mPost <- liftIO (storeGet (envPosts env) pid)
  case mPost of
    Nothing -> notFoundView (viewerOf user)
    Just pv
      | postAuthorId p == userId (authedUser user) -> act p
      | otherwise -> forbiddenView (viewerOf user)
      where
        p = pvPost pv

formTitleBody :: ActionM (Text, Text)
formTitleBody = (,) <$> formParam "title" <*> formParam "body"

previewResponse :: Env -> AuthUser -> PostTarget -> Text -> Text -> ActionM ()
previewResponse env user target title body =
  renderView
    ( renderPreview
        (viewerOf user)
        target
        title
        body
        (signDraft (tokenKey (envKeys env)) target (mkDraft title body))
    )

withPreviewed
  :: Env
  -> AuthUser
  -> PostTarget
  -> Text
  -> Text
  -> (Article 'Previewed -> ActionM ())
  -> ActionM ()
withPreviewed env user target title body act = do
  mTok <- formParamMaybe "token"
  case mTok >>= \t -> verifyPreviewed (tokenKey (envKeys env)) target title body (Token t) of
    Just previewed -> act previewed
    Nothing        -> status badRequest400 >> previewResponse env user target title body

publishPost :: Env -> AuthUser -> Article 'Previewed -> IO Post
publishPost env author a =
  storeInsert
    (envPosts env)
    (userId (authedUser author))
    (NewPost (articleTitle a) (articleBody a))

publishUpdate :: Env -> Int -> Article 'Previewed -> IO (Maybe Post)
publishUpdate env pid a = storeUpdate (envPosts env) pid (NewPost (articleTitle a) (articleBody a))
