module Infrastructure.Platform
  ( Lock
  , tryLock
  , unlock
  , createPrivateDirectory
  , securePrivateDirectory
  , appendPrivateFile
  , isRunnable
  , environmentName
  , executableExtensions
  , isolate
  , killTree
  , ignoreBrokenPipe
  , awaitTermination
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, onException, try, tryJust)
import Control.Monad (forever, guard, unless, void, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Char (toUpper)
import Data.Maybe (fromMaybe)
import GHC.IO.Handle.Lock (LockMode (ExclusiveLock), hTryLock)
import System.Directory
  ( createDirectory
  , doesDirectoryExist
  , doesFileExist
  , executable
  , getPermissions
  , pathIsSymbolicLink
  )
import System.IO
  ( BufferMode (NoBuffering)
  , Handle
  , IOMode (AppendMode, ReadWriteMode)
  , hClose
  , hSetBuffering
  , openBinaryFile
  , withBinaryFile
  )
import System.IO.Error (isAlreadyInUseError, mkIOError, permissionErrorType)
import System.Process
  ( CreateProcess (create_group, use_process_jobs)
  , ProcessHandle
  , terminateProcess
  )

newtype Lock = Lock Handle

refuse :: String -> FilePath -> IO a
refuse reason path = ioError (mkIOError permissionErrorType reason Nothing (Just path))

isLink :: FilePath -> IO Bool
isLink path = do
  checked <- try (pathIsSymbolicLink path)
  pure (either (\(_ :: IOException) -> False) id checked)

tryLock :: FilePath -> IO (Maybe Lock)
tryLock path = do
  linked <- isLink path
  when linked (refuse "lock file is a symbolic link" path)
  opened <- tryJust (guard . isAlreadyInUseError) (openBinaryFile path ReadWriteMode)
  case opened of
    Left () -> pure Nothing
    Right handle -> do
      locked <- hTryLock handle ExclusiveLock `onException` hClose handle
      let outcome
            | locked = pure (Just (Lock handle))
            | otherwise = hClose handle >> pure Nothing
      outcome

unlock :: Lock -> IO ()
unlock (Lock handle) = hClose handle

createPrivateDirectory :: FilePath -> IO ()
createPrivateDirectory = createDirectory

securePrivateDirectory :: FilePath -> IO ()
securePrivateDirectory path = do
  linked <- isLink path
  when linked (refuse "profile directory is a symbolic link" path)
  exists <- doesDirectoryExist path
  unless exists (refuse "profile path is not a directory" path)

appendPrivateFile :: FilePath -> ByteString -> IO ()
appendPrivateFile path bytes = do
  linked <- isLink path
  when linked (refuse "file is a symbolic link" path)
  withBinaryFile path AppendMode $ \handle ->
    hSetBuffering handle NoBuffering >> ByteString.hPut handle bytes

isRunnable :: FilePath -> IO Bool
isRunnable path = do
  checked <- try (doesFileExist path >>= accessible)
  pure (either (\(_ :: IOException) -> False) id checked)
  where
    accessible exists
      | exists = executable <$> getPermissions path
      | otherwise = pure False

environmentName :: String -> String
environmentName = map toUpper

splitOnSemicolon :: String -> [String]
splitOnSemicolon value = case break (== ';') value of
  (entry, []) -> [entry]
  (entry, _ : rest) -> entry : splitOnSemicolon rest

defaultExtensions :: String
defaultExtensions = ".COM;.EXE;.BAT;.CMD"

executableExtensions :: [(String, String)] -> [String]
executableExtensions environment = "" : filter (not . null) (splitOnSemicolon configured)
  where
    configured =
      fromMaybe
        defaultExtensions
        (lookup "PATHEXT" [(environmentName name, value) | (name, value) <- environment])

isolate :: CreateProcess -> CreateProcess
isolate description = description {create_group = True, use_process_jobs = True}

quietly :: IO () -> IO ()
quietly action = void (try action :: IO (Either IOException ()))

killTree :: ProcessHandle -> Maybe Int -> IO ()
killTree handle _ = quietly (terminateProcess handle)

ignoreBrokenPipe :: IO ()
ignoreBrokenPipe = pure ()

awaitTermination :: IO ()
awaitTermination = forever (threadDelay 60000000)
