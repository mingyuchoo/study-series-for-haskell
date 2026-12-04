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
import Control.Monad (guard, unless)
import Data.Text qualified as Text
import Infrastructure.Platform qualified as Platform
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import System.Directory (doesDirectoryExist, getCurrentDirectory, getHomeDirectory)
import System.Environment (lookupEnv)
import System.FilePath (isRelative, takeDirectory, (</>))
import System.IO.Error (alreadyExistsErrorType, isAlreadyExistsError, mkIOError)

data Profile = Profile
  { provider :: Provider
  , home :: FilePath
  }

data Attempt
  = Acquired Platform.Lock
  | Busy
  | Failed Error

lockFileName :: FilePath
lockFileName = ".operation.lock"

retryIntervalMicroseconds :: Int
retryIntervalMicroseconds = 10000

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
      tryJust (guard . isAlreadyExistsError) (Platform.createPrivateDirectory path)
    case created of
      Right () -> pure ()
      Left () -> do
        createdElsewhere <- doesDirectoryExist path
        unless createdElsewhere $
          ioError (mkIOError alreadyExistsErrorType "not a directory" Nothing (Just path))

describe :: IOException -> Error
describe = Error.ProfileUnavailable . Text.pack . show

prepare :: FilePath -> Provider -> IO (Either Error Profile)
prepare root selected = do
  directory <- (</> Text.unpack (Provider.name selected)) <$> absolute root
  created <-
    try $ do
      createPrivateDirectory directory
      Platform.securePrivateDirectory directory
  pure $ case created of
    Left failure -> Left (describe failure)
    Right () -> Right Profile {provider = selected, home = directory}

provider :: Profile -> Provider
provider profile = profile.provider

home :: Profile -> FilePath
home profile = profile.home

tryAcquire :: Profile -> IO Attempt
tryAcquire profile = do
  attempted <- try (Platform.tryLock (profile.home </> lockFileName))
  pure $ case attempted of
    Left failure -> Failed (describe failure)
    Right Nothing -> Busy
    Right (Just lock) -> Acquired lock

runHolding :: Platform.Lock -> IO a -> IO a
runHolding lock operation = operation `finally` Platform.unlock lock

withLock :: Profile -> IO (Either Error a) -> IO (Either Error a)
withLock profile operation = do
  attempt <- tryAcquire profile
  case attempt of
    Acquired lock -> runHolding lock operation
    Busy -> pure (Left Error.ProfileBusy)
    Failed failure -> pure (Left failure)

withLockWaiting :: IO () -> Profile -> IO (Either Error a) -> IO (Either Error a)
withLockWaiting onWait profile operation = attemptLock False
  where
    attemptLock announced = do
      attempt <- tryAcquire profile
      case attempt of
        Acquired lock -> runHolding lock operation
        Failed failure -> pure (Left failure)
        Busy -> do
          unless announced onWait
          threadDelay retryIntervalMicroseconds
          attemptLock True
