module PlatformSupport
  ( isAlive
  , hasMode
  , linkDirectory
  , linkFile
  ) where

import Control.Exception (IOException, try)
import Data.List (isInfixOf)
import System.Directory (createDirectoryLink, createFileLink)
import System.Process (readProcess)

isAlive :: Int -> IO Bool
isAlive pid = do
  listed <-
    try (readProcess "tasklist" ["/FI", "PID eq " <> show pid, "/FO", "CSV", "/NH"] "")
  pure (either (\(_ :: IOException) -> False) (isInfixOf ("\"" <> show pid <> "\"")) listed)

hasMode :: Int -> FilePath -> IO Bool
hasMode _ _ = pure True

linked :: IO () -> IO Bool
linked create = do
  created <- try create
  pure (either (\(_ :: IOException) -> False) (const True) created)

linkDirectory :: FilePath -> FilePath -> IO Bool
linkDirectory target link = linked (createDirectoryLink target link)

linkFile :: FilePath -> FilePath -> IO Bool
linkFile target link = linked (createFileLink target link)
