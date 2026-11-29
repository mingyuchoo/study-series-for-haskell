module Blog.App
  ( Env (..)
  , application
  ) where

import Data.Text (Text)
import Data.Text.Lazy qualified as TL
import Data.Text.Lazy.Encoding qualified as TLE
import Network.Wai.Middleware.Gzip (defaultGzipSettings, gzip)
import Web.Scotty (ActionM, ScottyM, get, middleware, raw, setHeader, text)

import Blog.App.AuthRoutes (authRoutes)
import Blog.App.Common (Env (..))
import Blog.App.PostRoutes (postRoutes)
import Blog.App.ProfileRoutes (profileRoutes)
import Blog.Routes qualified as R
import Blog.View.Assets (authCss, orgEditorScript, pageCss, themeToggleScript)

application :: Env -> ScottyM ()
application env = do
  middleware (gzip defaultGzipSettings)
  get R.health $ text "ok"
  staticRoutes
  authRoutes env
  postRoutes env
  profileRoutes env

staticRoutes :: ScottyM ()
staticRoutes = do
  get R.staticAppCss $ serveAsset css pageCss
  get R.staticAuthCss $ serveAsset css authCss
  get R.staticThemeToggle $ serveAsset js themeToggleScript
  get R.staticOrgEditor $ serveAsset js orgEditorScript
  where
    css = "text/css; charset=utf-8"
    js = "text/javascript; charset=utf-8"

serveAsset :: TL.Text -> Text -> ActionM ()
serveAsset contentType body = do
  setHeader "Content-Type" contentType
  setHeader "Cache-Control" "public, max-age=3600"
  raw (TLE.encodeUtf8 (TL.fromStrict body))
