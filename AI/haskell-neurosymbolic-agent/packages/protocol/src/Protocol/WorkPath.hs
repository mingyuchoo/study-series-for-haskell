module Protocol.WorkPath
  ( locate
  ) where

import System.FilePath ((</>))

expand :: FilePath -> FilePath -> FilePath
expand home = \case
  "~" -> home
  '~' : '/' : rest -> home </> rest
  path -> path

locate :: FilePath -> FilePath -> FilePath -> FilePath
locate home base requested = base </> expand home requested
