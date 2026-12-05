module Infrastructure.WorkDirectory
  ( make
  , resolve
  , subdirectories
  ) where

import Application.Roles.Navigator (Navigator (Navigator))
import Application.Roles.Navigator qualified as Navigator
import Control.Exception (IOException, try)
import Control.Monad (filterM)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.WorkPath qualified as WorkPath
import System.Directory
  ( canonicalizePath
  , doesDirectoryExist
  , getHomeDirectory
  , listDirectory
  )
import System.FilePath (dropTrailingPathSeparator, splitFileName, (</>))

make :: FilePath -> Navigator IO
make base =
  Navigator
    { resolve = fmap (fmap Text.pack) . resolve base . Text.unpack
    , subdirectories = fmap (map Text.pack) . subdirectories base . Text.unpack
    }

refusal :: FilePath -> Error
refusal path = Error.InvalidInput ("Not a directory: " <> Text.pack path)

resolve :: FilePath -> FilePath -> IO (Either Error FilePath)
resolve base requested = do
  home <- getHomeDirectory
  let located = WorkPath.locate home base requested
  resolved <- try (canonicalizePath located)
  case resolved of
    Left (_ :: IOException) -> pure (Left (refusal located))
    Right path -> admit located path <$> doesDirectoryExist path
  where
    admit located path exists
      | exists = Right (dropTrailingPathSeparator path)
      | otherwise = Left (refusal located)

subdirectories :: FilePath -> FilePath -> IO [FilePath]
subdirectories base partial = do
  home <- getHomeDirectory
  let (parent, prefix) = splitFileName partial
      located = WorkPath.locate home base parent
  listed <- try (listDirectory located)
  case listed of
    Left (_ :: IOException) -> pure []
    Right names -> filterM (doesDirectoryExist . (located </>)) (WorkPath.matching prefix names)
