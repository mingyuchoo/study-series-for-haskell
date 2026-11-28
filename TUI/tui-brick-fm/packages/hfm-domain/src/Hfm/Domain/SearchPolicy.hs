module Hfm.Domain.SearchPolicy (shouldExclude) where

import           System.FilePath (takeFileName)

excludePatterns :: [String]
excludePatterns =
  [ "node_modules"
  , "dist"
  , "dist-newstyle"
  , "build"
  , "target"
  ]

shouldExclude :: FilePath -> Bool
shouldExclude path =
  let name = takeFileName path
   in name `elem` excludePatterns || isHidden name
  where
    isHidden name = case name of
      '.' : _ -> name `notElem` [".", ".."]
      _       -> False

