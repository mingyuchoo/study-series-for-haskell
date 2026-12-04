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

import Control.Concurrent (newEmptyMVar, takeMVar, tryPutMVar)
import Control.Exception (IOException, bracket, throwIO, try)
import Control.Monad (unless, void, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Foldable (traverse_)
import Foreign.C.Error (Errno (Errno), eACCES, eAGAIN)
import GHC.IO.Exception (IOException (ioe_errno))
import System.FilePath (takeDirectory)
import System.IO
  ( BufferMode (NoBuffering)
  , SeekMode (AbsoluteSeek)
  , hClose
  , hSetBuffering
  )
import System.IO.Error (mkIOError, permissionErrorType)
import System.Posix.Directory (createDirectory)
import System.Posix.Files
  ( fileAccess
  , fileOwner
  , getFileStatus
  , getSymbolicLinkStatus
  , isDirectory
  , isRegularFile
  , isSymbolicLink
  , setFileMode
  )
import System.Posix.IO
  ( LockRequest (WriteLock)
  , OpenFileFlags (append, cloexec, creat, nofollow)
  , OpenMode (ReadWrite, WriteOnly)
  , closeFd
  , defaultFileFlags
  , fdToHandle
  , openFd
  , setLock
  )
import System.Posix.Signals
  ( Handler (Catch, Ignore)
  , installHandler
  , sigHUP
  , sigKILL
  , sigPIPE
  , sigTERM
  , signalProcessGroup
  )
import System.Posix.Types (Fd, FileMode)
import System.Posix.User (getEffectiveUserID)
import System.Process (CreateProcess (close_fds, create_group), ProcessHandle)

newtype Lock = Lock Fd

directoryPermissions :: FileMode
directoryPermissions = 0o700

filePermissions :: FileMode
filePermissions = 0o600

isHeldElsewhere :: IOException -> Bool
isHeldElsewhere failure = case ioe_errno failure of
  Just code -> Errno code `elem` [eAGAIN, eACCES]
  Nothing -> False

tryLock :: FilePath -> IO (Maybe Lock)
tryLock path = do
  descriptor <-
    openFd
      path
      ReadWrite
      defaultFileFlags {creat = Just filePermissions, cloexec = True, nofollow = True}
  locked <- try (setLock descriptor (WriteLock, AbsoluteSeek, 0, 0))
  case locked of
    Right () -> pure (Just (Lock descriptor))
    Left failure -> do
      closeFd descriptor
      let refusal
            | isHeldElsewhere failure = pure Nothing
            | otherwise = throwIO failure
      refusal

unlock :: Lock -> IO ()
unlock (Lock descriptor) = closeFd descriptor

createPrivateDirectory :: FilePath -> IO ()
createPrivateDirectory path = createDirectory path directoryPermissions

refuse :: String -> FilePath -> IO a
refuse reason path = ioError (mkIOError permissionErrorType reason Nothing (Just path))

requireOwned :: FilePath -> IO ()
requireOwned path = do
  user <- getEffectiveUserID
  status <- getFileStatus path
  when (fileOwner status /= user) (refuse "profile directory belongs to another user" path)

securePrivateDirectory :: FilePath -> IO ()
securePrivateDirectory path = do
  requireOwned (takeDirectory path)
  status <- getSymbolicLinkStatus path
  when (isSymbolicLink status) (refuse "profile directory is a symbolic link" path)
  unless (isDirectory status) (refuse "profile path is not a directory" path)
  requireOwned path
  setFileMode path directoryPermissions

appendPrivateFile :: FilePath -> ByteString -> IO ()
appendPrivateFile path bytes =
  bracket
    ( openFd
        path
        WriteOnly
        defaultFileFlags
          { append = True
          , creat = Just filePermissions
          , cloexec = True
          , nofollow = True
          }
        >>= fdToHandle
    )
    hClose
    (\handle -> hSetBuffering handle NoBuffering >> ByteString.hPut handle bytes)

isRunnable :: FilePath -> IO Bool
isRunnable path = do
  checked <- try (getFileStatus path >>= accessible)
  pure (either (\(_ :: IOException) -> False) id checked)
  where
    accessible status
      | isRegularFile status = fileAccess path False False True
      | otherwise = pure False

environmentName :: String -> String
environmentName = id

executableExtensions :: [(String, String)] -> [String]
executableExtensions = const [""]

isolate :: CreateProcess -> CreateProcess
isolate description = description {close_fds = True, create_group = True}

quietly :: IO () -> IO ()
quietly action = void (try action :: IO (Either IOException ()))

killTree :: ProcessHandle -> Maybe Int -> IO ()
killTree _ = traverse_ (quietly . signalProcessGroup sigKILL . fromIntegral)

ignoreBrokenPipe :: IO ()
ignoreBrokenPipe = void (installHandler sigPIPE Ignore Nothing)

awaitTermination :: IO ()
awaitTermination = do
  received <- newEmptyMVar
  traverse_
    (\signal -> installHandler signal (Catch (void (tryPutMVar received ()))) Nothing)
    [sigTERM, sigHUP]
  takeMVar received
