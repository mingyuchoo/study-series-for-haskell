module Infrastructure.Executable
  ( candidates
  , pathVariable
  , resolve
  ) where

import Control.Exception (IOException, try)
import Control.Monad (filterM)
import Data.Maybe (listToMaybe)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Directory (getCurrentDirectory)
import System.FilePath (isRelative, (</>))
import System.Posix.Files (fileAccess, getFileStatus, isRegularFile)

isPath :: String -> Bool
isPath = elem '/'

absolute :: FilePath -> FilePath -> FilePath
absolute workingDirectory name
  | isRelative name = workingDirectory <> "/" <> name
  | otherwise = name

splitOnColon :: String -> [String]
splitOnColon value = case break (== ':') value of
  (entry, []) -> [entry]
  (entry, _ : rest) -> entry : splitOnColon rest

searchDirectories :: Maybe String -> [FilePath]
searchDirectories = \case
  Nothing -> []
  Just value ->
    [ directory
    | directory <- splitOnColon value
    , not (null directory)
    , not (isRelative directory)
    ]

candidates :: Maybe String -> FilePath -> String -> [FilePath]
candidates searchPath workingDirectory name
  | null name = []
  | isPath name = [absolute workingDirectory name]
  | otherwise = map (</> name) (searchDirectories searchPath)

pathVariable :: [(String, String)] -> Maybe String
pathVariable = lookup "PATH"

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
    filterM isRunnable (candidates (pathVariable environment) workingDirectory name)
  pure (maybe (Left (Error.RuntimeNotFound (Text.pack name))) Right (listToMaybe runnable))
