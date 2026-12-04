module PlatformSupport
  ( isAlive
  , hasMode
  , linkDirectory
  , linkFile
  ) where

import Control.Exception (IOException, try)
import Data.Bits ((.&.))
import System.Posix.Files (createSymbolicLink, fileMode, getFileStatus)
import System.Posix.Signals (nullSignal, signalProcess)
import System.Posix.Types (FileMode)

isAlive :: Int -> IO Bool
isAlive pid = do
  probed <- try (signalProcess nullSignal (fromIntegral pid))
  pure (either (\(_ :: IOException) -> False) (const True) probed)

hasMode :: FileMode -> FilePath -> IO Bool
hasMode expected path = do
  status <- getFileStatus path
  pure (fileMode status .&. 0o777 == expected)

linkDirectory :: FilePath -> FilePath -> IO Bool
linkDirectory target link = createSymbolicLink target link >> pure True

linkFile :: FilePath -> FilePath -> IO Bool
linkFile = linkDirectory
