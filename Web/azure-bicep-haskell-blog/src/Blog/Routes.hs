module Blog.Routes
  ( health
  , home
  , login
  , logout
  , postByIdPattern
  , postDeletePath
  , postDeletePattern
  , postDraftPath
  , postDraftPattern
  , postEditPath
  , postEditPattern
  , postPath
  , postPreviewPath
  , postPreviewPattern
  , postsCollection
  , postsDraft
  , postsNew
  , postsPreview
  , previewFragment
  , profile
  , profilePassword
  , profileTheme
  , signup
  , signupResend
  , signupVerify
  , staticAppCss
  , staticAuthCss
  , staticOrgEditor
  , staticThemeToggle
  , userByIdPattern
  , userPath
  ) where

import Data.String (IsString, fromString)


home, health, signup, login, logout, profile :: (IsString s) => s
home = "/"
health = "/health"
signup = "/signup"
login = "/login"
logout = "/logout"
profile = "/profile"

signupVerify, signupResend :: (IsString s) => s
signupVerify = "/signup/verify"
signupResend = "/signup/resend"

profilePassword, profileTheme :: (IsString s) => s
profilePassword = "/profile/password"
profileTheme = "/profile/theme"

postsNew, postsCollection, postsPreview, postsDraft, previewFragment :: (IsString s) => s
postsNew = "/posts/new"
postsCollection = "/posts"
postsPreview = "/posts/preview"
postsDraft = "/posts/draft"
previewFragment = "/preview-fragment"


staticAppCss, staticAuthCss, staticThemeToggle, staticOrgEditor :: (IsString s) => s
staticAppCss = "/static/app.css"
staticAuthCss = "/static/auth.css"
staticThemeToggle = "/static/theme-toggle.js"
staticOrgEditor = "/static/org-editor.js"


userByIdPattern, postByIdPattern :: (IsString s) => s
userByIdPattern = "/users/:id"
postByIdPattern = "/posts/:id"

postEditPattern
  , postPreviewPattern
  , postDraftPattern
  , postDeletePattern
    :: (IsString s) => s
postEditPattern = "/posts/:id/edit"
postPreviewPattern = "/posts/:id/preview"
postDraftPattern = "/posts/:id/draft"
postDeletePattern = "/posts/:id/delete"


userPath :: (IsString s) => Int -> s
userPath uid = fromString ("/users/" <> show uid)

postPath :: (IsString s) => Int -> s
postPath pid = fromString ("/posts/" <> show pid)

postEditPath :: (IsString s) => Int -> s
postEditPath pid = fromString ("/posts/" <> show pid <> "/edit")

postPreviewPath :: (IsString s) => Int -> s
postPreviewPath pid = fromString ("/posts/" <> show pid <> "/preview")

postDraftPath :: (IsString s) => Int -> s
postDraftPath pid = fromString ("/posts/" <> show pid <> "/draft")

postDeletePath :: (IsString s) => Int -> s
postDeletePath pid = fromString ("/posts/" <> show pid <> "/delete")
