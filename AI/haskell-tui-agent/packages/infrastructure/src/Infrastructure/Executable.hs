module Infrastructure.Executable
  ( candidates
  , pathVariable
  , resolve
  ) where

import Control.Monad (filterM)
import Data.Maybe (listToMaybe)
import Data.Text qualified as Text
import Infrastructure.Platform qualified as Platform
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Directory (getCurrentDirectory)
import System.FilePath (isPathSeparator, isRelative, splitSearchPath, (</>))

isPath :: String -> Bool
isPath = any isPathSeparator

absolute :: FilePath -> FilePath -> FilePath
absolute workingDirectory name
  | isRelative name = workingDirectory </> name
  | otherwise = name

searchDirectories :: Maybe String -> [FilePath]
searchDirectories = \case
  Nothing -> []
  Just value -> filter (not . isRelative) (splitSearchPath value)

candidates :: Maybe String -> FilePath -> String -> [FilePath]
candidates searchPath workingDirectory name
  | null name = []
  | isPath name = [absolute workingDirectory name]
  | otherwise = map (</> name) (searchDirectories searchPath)

pathVariable :: [(String, String)] -> Maybe String
pathVariable environment =
  listToMaybe
    [ value
    | (name, value) <- environment
    , Platform.environmentName name == Platform.environmentName "PATH"
    ]

resolve :: [(String, String)] -> String -> IO (Either Error FilePath)
resolve environment name = do
  workingDirectory <- getCurrentDirectory
  runnable <-
    filterM
      Platform.isRunnable
      [ candidate <> extension
      | candidate <- candidates (pathVariable environment) workingDirectory name
      , extension <- Platform.executableExtensions environment
      ]
  pure (maybe (Left (Error.RuntimeNotFound (Text.pack name))) Right (listToMaybe runnable))
