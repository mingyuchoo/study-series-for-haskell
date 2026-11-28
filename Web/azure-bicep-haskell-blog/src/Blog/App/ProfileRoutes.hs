module Blog.App.ProfileRoutes
  ( profileRoutes
  ) where

import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Data.Text qualified as T
import Network.HTTP.Types.Status (badRequest400)
import Web.Scotty (ActionM, ScottyM, formParam, get, pathParam, post, redirect, status)

import Blog.App.Common
  ( Env (..)
  , currentViewer
  , notFoundView
  , renderView
  , viewerOf
  , withAuth
  )
import Blog.Auth (AuthUser, authedUser, hashPassword, verifyPassword)
import Blog.Post (PostStore (..))
import Blog.Routes qualified as R
import Blog.User (User (..), UserStore (..), parseTheme)
import Blog.View (renderProfile)

profileRoutes :: Env -> ScottyM ()
profileRoutes env = do
  get R.profile $ withAuth env $ \user ->
    ownProfileView env user Nothing

  post R.profile $ withAuth env $ \user -> do
    name <- formParam "name"
    bio <- formParam "bio"
    if T.null (T.strip name)
      then status badRequest400 >> ownProfileView env user (Just "표시 이름을 입력하세요.")
      else do
        _ <- liftIO (userUpdateProfile (envUsers env) (userId (authedUser user)) name bio)
        redirect R.profile

  post R.profilePassword $ withAuth env $ \user -> do
    let u = authedUser user
    current <- formParam "current"
    new <- formParam "new"
    confirm <- formParam "confirm"
    if not (verifyPassword current (userPasswordHash u))
      then status badRequest400 >> ownProfileView env user (Just "현재 비밀번호가 올바르지 않습니다.")
      else
        if T.length new < 8
          then status badRequest400 >> ownProfileView env user (Just "새 비밀번호는 8자 이상이어야 합니다.")
          else
            if new /= confirm
              then status badRequest400 >> ownProfileView env user (Just "새 비밀번호가 일치하지 않습니다.")
              else do
                hash <- liftIO (hashPassword new)
                _ <- liftIO (userUpdatePassword (envUsers env) (userId u) hash)
                redirect R.profile

  post R.profileTheme $ withAuth env $ \user -> do
    theme <- formParam "theme"
    _ <- liftIO (userUpdateTheme (envUsers env) (userId (authedUser user)) (parseTheme theme))
    redirect R.profile

  get R.userByIdPattern $ do
    viewer <- currentViewer env
    uid <- pathParam "id"
    mUser <- liftIO (userById (envUsers env) uid)
    case mUser of
      Just u -> do
        posts <- liftIO (storeListByAuthor (envPosts env) (userId u))
        renderView (renderProfile viewer u posts False Nothing)
      Nothing -> notFoundView viewer

ownProfileView :: Env -> AuthUser -> Maybe Text -> ActionM ()
ownProfileView env user mErr = do
  let u = authedUser user
  posts <- liftIO (storeListByAuthor (envPosts env) (userId u))
  renderView (renderProfile (viewerOf user) u posts True mErr)
