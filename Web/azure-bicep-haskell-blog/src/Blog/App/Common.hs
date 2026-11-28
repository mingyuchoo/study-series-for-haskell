module Blog.App.Common
  (
    Env (..)
  , renderView
  , notFoundView
  , forbiddenView
  , currentViewer
  , viewerOf
  , withAuth
  , startSession
  , endSession
  , hashCode
  ) where

import Control.Monad.IO.Class (liftIO)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Data.Text.Lazy qualified as TL
import Data.Text.Lazy.Encoding qualified as TLE
import Data.Time.Clock (addUTCTime, getCurrentTime)
import Network.HTTP.Types.Status (forbidden403, notFound404)
import Text.Blaze.Html (Html)
import Text.Blaze.Html.Renderer.Text (renderHtml)
import Web.Cookie (parseCookies)
import Web.Scotty (ActionM, addHeader, header, html, redirect, status)

import Blog.Auth
  ( AuthUser
  , authedUser
  , hmacHex
  , makeSessionValue
  , renderClearSetCookie
  , renderSessionSetCookie
  , resolveSession
  , sessionCookieName
  , sessionTtlSeconds
  )
import Blog.Email (EmailSender)
import Blog.Keys (AppKeys (..))
import Blog.Post (PostStore)
import Blog.Routes qualified as R
import Blog.User (User (..), UserStore (..))
import Blog.Verification (VerificationStore)
import Blog.View (Viewer, ViewerInfo (..), renderForbidden, renderNotFound)

data Env = Env
  { envKeys   :: AppKeys
  , envUsers  :: UserStore
  , envPosts  :: PostStore
  , envSender :: EmailSender
  , envVerify :: VerificationStore
  }

renderView :: Html -> ActionM ()
renderView = html . renderHtml

notFoundView :: Viewer -> ActionM ()
notFoundView viewer = do
  status notFound404
  renderView (renderNotFound viewer)

forbiddenView :: Viewer -> ActionM ()
forbiddenView viewer = do
  status forbidden403
  renderView (renderForbidden viewer)

currentUser :: Env -> ActionM (Maybe AuthUser)
currentUser env = do
  mCookieHdr <- header "Cookie"
  case mCookieHdr >>= sessionValueFromHeader of
    Nothing -> pure Nothing
    Just val -> do
      now <- liftIO getCurrentTime
      liftIO (resolveSession (sessionKey (envKeys env)) now (userById (envUsers env)) val)

currentViewer :: Env -> ActionM Viewer
currentViewer env = fmap (fmap viewerInfo) (currentUser env)

viewerInfo :: AuthUser -> ViewerInfo
viewerInfo au = ViewerInfo (userId u) (userName u) (userTheme u)
  where
    u = authedUser au

viewerOf :: AuthUser -> Viewer
viewerOf = Just . viewerInfo

withAuth :: Env -> (AuthUser -> ActionM ()) -> ActionM ()
withAuth env act = do
  mUser <- currentUser env
  maybe (redirect R.login) act mUser

sessionValueFromHeader :: TL.Text -> Maybe Text
sessionValueFromHeader h =
  fmap TE.decodeUtf8 (lookup sessionCookieName cookies)
  where
    cookies = parseCookies (LBS.toStrict (TLE.encodeUtf8 h))

startSession :: Env -> User -> ActionM ()
startSession env user = do
  now <- liftIO getCurrentTime
  let expiry = addUTCTime (fromIntegral sessionTtlSeconds) now
  addHeader
    "Set-Cookie"
    (renderSessionSetCookie (makeSessionValue (sessionKey (envKeys env)) (userId user) expiry))

endSession :: ActionM ()
endSession = addHeader "Set-Cookie" renderClearSetCookie

hashCode :: Env -> Text -> Text
hashCode env = hmacHex (verifyKey (envKeys env))
