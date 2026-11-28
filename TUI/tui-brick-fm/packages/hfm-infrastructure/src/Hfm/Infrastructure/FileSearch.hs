module Hfm.Infrastructure.FileSearch
    ( listFilesRecursive
    , shouldExclude
    ) where

import           Control.Exception       (SomeException, catch)
import           Control.Monad           (forM)

import           Hfm.Domain.SearchPolicy (shouldExclude)

import           System.Directory        (doesDirectoryExist, listDirectory)
import           System.FilePath         ((</>))

listFilesRecursive :: FilePath -> IO [FilePath]
listFilesRecursive dir = do
  (listDirectory dir >>= processEntries dir) `catch` handleError
  where
    handleError :: SomeException -> IO [FilePath]
    handleError _ = return []

    processEntries :: FilePath -> [FilePath] -> IO [FilePath]
    processEntries baseDir entries = do
      paths <- forM entries $ \entry -> do
        let path = baseDir </> entry
        if shouldExclude entry
          then return []
          else do
            isDir <- doesDirectoryExist path `catch` \(_ :: SomeException) -> return False
            if isDir
              then listFilesRecursive path
              else return [path]
      return $ concat paths
