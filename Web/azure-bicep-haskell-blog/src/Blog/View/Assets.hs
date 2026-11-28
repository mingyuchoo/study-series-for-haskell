{-# LANGUAGE TemplateHaskell #-}

module Blog.View.Assets
  ( pageCss
  , authCss
  , themeInitScript
  , themeToggleScript
  , orgEditorScript
  ) where

import Data.FileEmbed (embedFile)
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf8)

pageCss :: Text
pageCss = decodeUtf8 $(embedFile "assets/app.css")

authCss :: Text
authCss = decodeUtf8 $(embedFile "assets/auth.css")

themeInitScript :: Text
themeInitScript = decodeUtf8 $(embedFile "assets/theme-init.js")

themeToggleScript :: Text
themeToggleScript = decodeUtf8 $(embedFile "assets/theme-toggle.js")

orgEditorScript :: Text
orgEditorScript = decodeUtf8 $(embedFile "assets/org-editor.js")
