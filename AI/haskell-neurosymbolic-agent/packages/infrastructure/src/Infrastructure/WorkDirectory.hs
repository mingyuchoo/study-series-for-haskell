module Infrastructure.WorkDirectory
  ( resolve
  ) where

import Control.Exception (IOException, try)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Directory (canonicalizePath, doesDirectoryExist, getHomeDirectory)
import System.FilePath (dropTrailingPathSeparator, (</>))

expand :: FilePath -> IO FilePath
expand = \case
  "~" -> getHomeDirectory
  '~' : '/' : rest -> (</> rest) <$> getHomeDirectory
  path -> pure path

refusal :: FilePath -> Error
refusal path = Error.InvalidInput ("Not a directory: " <> Text.pack path)

resolve :: FilePath -> FilePath -> IO (Either Error FilePath)
resolve base requested = do
  located <- (base </>) <$> expand requested
  resolved <- try (canonicalizePath located)
  case resolved of
    Left (_ :: IOException) -> pure (Left (refusal located))
    Right path -> do
      exists <- doesDirectoryExist path
      pure $
        if exists
          then Right (dropTrailingPathSeparator path)
          else Left (refusal located)
