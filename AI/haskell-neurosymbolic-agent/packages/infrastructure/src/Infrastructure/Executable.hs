module Infrastructure.Executable
  ( resolve
  ) where

import Control.Exception (IOException, try)
import Control.Monad (filterM)
import Data.Maybe (listToMaybe)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.ExecutablePath qualified as ExecutablePath
import System.Directory (getCurrentDirectory)
import System.Posix.Files (fileAccess, getFileStatus, isRegularFile)

isRunnable :: FilePath -> IO Bool
isRunnable path = do
  checked <- try (getFileStatus path >>= accessible)
  pure (either (\(_ :: IOException) -> False) id checked)
  where
    accessible status
      | isRegularFile status = fileAccess path False False True
      | otherwise = pure False

resolve :: [(String, String)] -> String -> IO (Either Error FilePath)
resolve environment name = do
  workingDirectory <- getCurrentDirectory
  runnable <-
    filterM
      isRunnable
      (ExecutablePath.candidates (ExecutablePath.pathVariable environment) workingDirectory name)
  pure (maybe (Left (Error.RuntimeNotFound (Text.pack name))) Right (listToMaybe runnable))
