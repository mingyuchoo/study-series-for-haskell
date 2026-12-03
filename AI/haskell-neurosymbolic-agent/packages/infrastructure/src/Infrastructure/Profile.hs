module Infrastructure.Profile
  ( Profile
  , defaultRoot
  , prepare
  , provider
  , home
  , withLock
  , withLockWaiting
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, finally, try, tryJust)
import Control.Monad (guard, unless, when)
import Data.Text qualified as Text
import Foreign.C.Error (Errno (Errno), eACCES, eAGAIN)
import GHC.IO.Exception (IOException (ioe_errno))
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import System.Directory (doesDirectoryExist, getCurrentDirectory, getHomeDirectory)
import System.Environment (lookupEnv)
import System.FilePath (isRelative, takeDirectory, (</>))
import System.IO (SeekMode (AbsoluteSeek))
import System.IO.Error
  ( alreadyExistsErrorType
  , isAlreadyExistsError
  , mkIOError
  , permissionErrorType
  )
import System.Posix.Directory (createDirectory)
import System.Posix.Files
  ( fileOwner
  , getFileStatus
  , getSymbolicLinkStatus
  , isDirectory
  , isSymbolicLink
  , setFileMode
  )
import System.Posix.IO
  ( LockRequest (WriteLock)
  , OpenFileFlags (cloexec, creat, nofollow)
  , OpenMode (ReadWrite)
  , closeFd
  , defaultFileFlags
  , openFd
  , setLock
  )
import System.Posix.Types (Fd, FileMode)
import System.Posix.User (getEffectiveUserID)

data Profile = Profile
  { provider :: Provider
  , home :: FilePath
  }

data Attempt
  = Acquired Fd
  | Busy
  | Failed Error

lockFileName :: FilePath
lockFileName = ".operation.lock"

retryIntervalMicroseconds :: Int
retryIntervalMicroseconds = 10000

privatePermissions :: FileMode
privatePermissions = 0o700

lockPermissions :: FileMode
lockPermissions = 0o600

defaultRoot :: IO FilePath
defaultRoot = do
  configured <- lookupEnv "HASKELL_AGENT_HOME"
  case configured of
    Just root | not (null root) -> pure root
    _ -> (</> ".haskell-agent") <$> getHomeDirectory

absolute :: FilePath -> IO FilePath
absolute path
  | isRelative path = (</> path) <$> getCurrentDirectory
  | otherwise = pure path

createPrivateDirectory :: FilePath -> IO ()
createPrivateDirectory path = do
  exists <- doesDirectoryExist path
  unless exists $ do
    createPrivateDirectory (takeDirectory path)
    created <-
      tryJust (guard . isAlreadyExistsError) (createDirectory path privatePermissions)
    case created of
      Right () -> pure ()
      Left () -> do
        createdElsewhere <- doesDirectoryExist path
        unless createdElsewhere $
          ioError (mkIOError alreadyExistsErrorType "not a directory" Nothing (Just path))

refuse :: String -> FilePath -> IO a
refuse reason path = ioError (mkIOError permissionErrorType reason Nothing (Just path))

requireOwned :: FilePath -> IO ()
requireOwned path = do
  user <- getEffectiveUserID
  status <- getFileStatus path
  when (fileOwner status /= user) (refuse "profile directory belongs to another user" path)

requirePrivateDirectory :: FilePath -> IO ()
requirePrivateDirectory path = do
  status <- getSymbolicLinkStatus path
  when (isSymbolicLink status) (refuse "profile directory is a symbolic link" path)
  unless (isDirectory status) (refuse "profile path is not a directory" path)
  requireOwned path

describe :: IOException -> Error
describe = Error.ProfileUnavailable . Text.pack . show

prepare :: FilePath -> Provider -> IO (Either Error Profile)
prepare root selected = do
  directory <- (</> Text.unpack (Provider.name selected)) <$> absolute root
  created <-
    try $ do
      createPrivateDirectory directory
      requireOwned (takeDirectory directory)
      requirePrivateDirectory directory
      setFileMode directory privatePermissions
  pure $ case created of
    Left failure -> Left (describe failure)
    Right () -> Right Profile {provider = selected, home = directory}

provider :: Profile -> Provider
provider profile = profile.provider

home :: Profile -> FilePath
home profile = profile.home

isHeldElsewhere :: IOException -> Bool
isHeldElsewhere failure = case ioe_errno failure of
  Just code -> Errno code `elem` [eAGAIN, eACCES]
  Nothing -> False

tryAcquire :: Profile -> IO Attempt
tryAcquire profile = do
  opened <-
    try $
      openFd
        (profile.home </> lockFileName)
        ReadWrite
        defaultFileFlags {creat = Just lockPermissions, cloexec = True, nofollow = True}
  case opened of
    Left failure -> pure (Failed (describe failure))
    Right descriptor -> do
      locked <- try (setLock descriptor (WriteLock, AbsoluteSeek, 0, 0))
      case locked of
        Right () -> pure (Acquired descriptor)
        Left failure -> do
          closeFd descriptor
          let refusal
                | isHeldElsewhere failure = Busy
                | otherwise = Failed (describe failure)
          pure refusal

runHolding :: Fd -> IO a -> IO a
runHolding descriptor operation = operation `finally` closeFd descriptor

withLock :: Profile -> IO (Either Error a) -> IO (Either Error a)
withLock profile operation = do
  attempt <- tryAcquire profile
  case attempt of
    Acquired descriptor -> runHolding descriptor operation
    Busy -> pure (Left Error.ProfileBusy)
    Failed failure -> pure (Left failure)

withLockWaiting :: IO () -> Profile -> IO (Either Error a) -> IO (Either Error a)
withLockWaiting onWait profile operation = attemptLock False
  where
    attemptLock announced = do
      attempt <- tryAcquire profile
      case attempt of
        Acquired descriptor -> runHolding descriptor operation
        Failed failure -> pure (Left failure)
        Busy -> do
          unless announced onWait
          threadDelay retryIntervalMicroseconds
          attemptLock True
