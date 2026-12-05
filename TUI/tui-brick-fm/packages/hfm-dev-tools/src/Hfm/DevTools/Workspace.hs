module Hfm.DevTools.Workspace
  ( readWorkspace
  ) where

import Control.Monad (forM)

import Data.List (isSuffixOf, sort)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text

import Hfm.DevTools.Architecture (Workspace, workspaceFolders)

import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO (IOMode (ReadMode), hSetEncoding, utf8, withFile)

readWorkspace :: FilePath -> IO Workspace
readWorkspace root = do
  manifests <- mapM readOptional (["stack.yaml", "cabal.project"] ++ map (++ "/package.yaml") workspaceFolders)
  sources <- forM workspaceFolders $ \folder -> collect (folder ++ sourceSubdir folder)
  pure (concat manifests ++ concat sources)
  where
    sourceSubdir folder = case folder of
      "apps/hfm" -> "/app"
      _          -> "/src"
    readOptional path = do
      exists <- doesFileExist (root </> path)
      case exists of
        True  -> readSource path
        False -> pure []
    readSource path = do
      contents <- withFile (root </> path) ReadMode $ \handle -> do
        hSetEncoding handle utf8
        Text.hGetContents handle
      pure [(path, Text.unpack contents)]
    collect path = do
      directory <- doesDirectoryExist (root </> path)
      case directory of
        False -> pure []
        True -> do
          names <- sort <$> listDirectory (root </> path)
          files <- forM names $ \name -> do
            let relative = path ++ "/" ++ name
            nested <- doesDirectoryExist (root </> relative)
            case nested of
              True -> collect relative
              False
                | ".hs" `isSuffixOf` relative -> readSource relative
                | otherwise -> pure []
          pure (concat files)
