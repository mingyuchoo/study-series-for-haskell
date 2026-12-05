module Hfm.Infrastructure.FileSearch
  ( listFilesRecursive
  , shouldExclude
  ) where

import Control.Exception (SomeException, catch)
import Control.Monad (forM)

import Hfm.Domain.SearchPolicy (shouldExclude)

import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath ((</>))

listFilesRecursive :: FilePath -> IO [FilePath]
listFilesRecursive dir = do
  (listDirectory dir >>= processEntries dir) `catch` handleError
  where
    handleError :: SomeException -> IO [FilePath]
    handleError _ = return []

    processEntries :: FilePath -> [FilePath] -> IO [FilePath]
    processEntries baseDir entries = do
      paths <- forM entries (processEntry baseDir)
      return $ concat paths

    processEntry :: FilePath -> FilePath -> IO [FilePath]
    processEntry baseDir entry
      | shouldExclude entry = return []
      | otherwise = do
          let path = baseDir </> entry
          isDir <- doesDirectoryExist path `catch` \(_ :: SomeException) -> return False
          case isDir of
            True  -> listFilesRecursive path
            False -> return [path]
