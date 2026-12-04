module Infrastructure.WorkDirectory
  ( resolve
  ) where

import Control.Exception (IOException, try)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.WorkPath qualified as WorkPath
import System.Directory (canonicalizePath, doesDirectoryExist, getHomeDirectory)
import System.FilePath (dropTrailingPathSeparator)

refusal :: FilePath -> Error
refusal path = Error.InvalidInput ("Not a directory: " <> Text.pack path)

resolve :: FilePath -> FilePath -> IO (Either Error FilePath)
resolve base requested = do
  home <- getHomeDirectory
  let located = WorkPath.locate home base requested
  resolved <- try (canonicalizePath located)
  case resolved of
    Left (_ :: IOException) -> pure (Left (refusal located))
    Right path -> do
      exists <- doesDirectoryExist path
      pure $
        if exists
          then Right (dropTrailingPathSeparator path)
          else Left (refusal located)
