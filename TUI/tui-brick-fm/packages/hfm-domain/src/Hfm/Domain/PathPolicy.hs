module Hfm.Domain.PathPolicy
  ( destinationPath
  , isWithin
  , requestedPath
  , validDestination
  , validDirectoryName
  ) where

import System.FilePath
  ( equalFilePath
  , isAbsolute
  , normalise
  , splitDirectories
  , takeFileName
  , (</>)
  )

validDestination :: FilePath -> Bool
validDestination input = not (null input) && input /= "." && input /= ".."

validDirectoryName :: FilePath -> Bool
validDirectoryName input = validDestination input && not (isAbsolute input) && takeFileName input == input

requestedPath :: FilePath -> FilePath -> FilePath
requestedPath cwd input
  | isAbsolute input = normalise input
  | otherwise = normalise (cwd </> input)

destinationPath :: FilePath -> FilePath -> Bool -> FilePath
destinationPath source requested isDirectory
  | isDirectory = requested </> takeFileName source
  | otherwise = requested

isWithin :: FilePath -> FilePath -> Bool
isWithin base path =
  let parent = splitDirectories (normalise base)
      candidate = splitDirectories (normalise path)
  in length parent <= length candidate && and (zipWith equalFilePath parent candidate)
