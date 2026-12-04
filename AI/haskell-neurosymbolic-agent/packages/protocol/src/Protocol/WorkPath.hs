module Protocol.WorkPath
  ( locate
  , matching
  ) where

import Data.List (isPrefixOf, sort)
import System.FilePath ((</>))

expand :: FilePath -> FilePath -> FilePath
expand home = \case
  "~" -> home
  '~' : '/' : rest -> home </> rest
  path -> path

locate :: FilePath -> FilePath -> FilePath -> FilePath
locate home base requested = base </> expand home requested

matching :: String -> [String] -> [String]
matching prefix = sort . filter wanted
  where
    hidden name = "." `isPrefixOf` name
    wanted name = prefix `isPrefixOf` name && (hidden prefix || not (hidden name))
