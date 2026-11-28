{-# LANGUAGE OverloadedStrings #-}

module LSP.State
    ( getDocumentContent
    ) where

import           Data.Text                   (Text)

import           Language.LSP.Protocol.Types (Uri, toNormalizedUri)
import           Language.LSP.Server         (LspM, getVirtualFile)
import           Language.LSP.VFS            (virtualFileText)

getDocumentContent :: Uri -> LspM config (Maybe Text)
getDocumentContent uri = do
  let normalizedUri = toNormalizedUri uri
  maybeVf <- getVirtualFile normalizedUri
  pure <| fmap virtualFileText maybeVf
  where
    (<|) = ($)
