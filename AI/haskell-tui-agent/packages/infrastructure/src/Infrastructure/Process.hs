module Infrastructure.Process
  ( Spec (..)
  , Process
  , spec
  , spawn
  , pid
  , stdout
  , stderr
  , write
  , closeStdin
  , awaitExit
  , awaitSuccess
  ) where

import Control.Exception (IOException, mask, mask_, try)
import Control.Monad (unless, void, when)
import Data.Bifunctor (bimap)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Foldable (traverse_)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.Executable qualified as Executable
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.RuntimeEnvironment qualified as RuntimeEnvironment
import System.Environment (getEnvironment)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.IO (Handle, hClose, hFlush, hSetBinaryMode)
import System.IO.Error (isDoesNotExistError)
import System.Posix.Signals (sigKILL, signalProcessGroup)
import System.Process
  ( CreateProcess (close_fds, create_group, cwd, env, std_err, std_in, std_out)
  , ProcessHandle
  , StdStream (CreatePipe)
  , createProcess
  , getPid
  , proc
  , waitForProcess
  )

data Spec = Spec
  { executable :: FilePath
  , arguments :: [String]
  , cwd :: FilePath
  , environment :: [(String, String)]
  }
  deriving stock (Eq, Show)

data Process = Process
  { handle :: ProcessHandle
  , childPid :: Maybe Int
  , input :: Handle
  , inputOpen :: IORef Bool
  , reaped :: IORef Bool
  , output :: Handle
  , errors :: Handle
  }

spec :: Profile -> String -> FilePath -> [Text] -> IO (Either Error Spec)
spec profile executable cwd arguments = do
  inherited <- getEnvironment
  let environment =
        map (bimap Text.unpack Text.unpack) $
          RuntimeEnvironment.prepare
            (Profile.provider profile)
            (Text.pack (Profile.home profile))
            (map (bimap Text.pack Text.pack) inherited)
  resolved <- Executable.resolve environment executable
  pure $ do
    path <- resolved
    Right Spec {executable = path, arguments = map Text.unpack arguments, cwd, environment}

startError :: FilePath -> IOException -> Error
startError executable failure
  | isDoesNotExistError failure = Error.RuntimeNotFound (Text.pack executable)
  | otherwise = Error.RuntimeStartFailed (Text.pack (show failure))

quietly :: IO () -> IO ()
quietly action = void (try action :: IO (Either IOException ()))

killGroup :: Maybe Int -> IO ()
killGroup = traverse_ (quietly . signalProcessGroup sigKILL . fromIntegral)

reap :: Process -> IO ()
reap process = do
  already <- atomicModifyIORef' process.reaped (True,)
  unless already (killGroup process.childPid)

terminate :: Process -> IO ()
terminate process = do
  reap process
  void (waitForProcess process.handle)
  traverse_ (quietly . hClose) [process.input, process.output, process.errors]

launch :: Scope -> Spec -> IO (Either Error Process)
launch scope description = mask_ $ do
  created <-
    createProcess
      (proc description.executable description.arguments)
        { cwd = Just description.cwd
        , env = Just description.environment
        , std_in = CreatePipe
        , std_out = CreatePipe
        , std_err = CreatePipe
        , close_fds = True
        , create_group = True
        }
  case created of
    (Just input, Just output, Just errors, handle) -> do
      traverse_ (`hSetBinaryMode` True) [input, output, errors]
      childPid <- fmap fromIntegral <$> getPid handle
      inputOpen <- newIORef True
      reaped <- newIORef False
      let process = Process {handle, childPid, input, inputOpen, reaped, output, errors}
      Scope.onRelease scope (terminate process)
      pure (Right process)
    (_, _, _, handle) -> do
      void (waitForProcess handle)
      pure (Left (Error.RuntimeStartFailed "native runtime pipes are unavailable"))

spawn :: Scope -> Spec -> IO (Either Error Process)
spawn scope description =
  either (Left . startError description.executable) id <$> try (launch scope description)

pid :: Process -> Int
pid process = fromMaybe 0 process.childPid

stdout :: Process -> Handle
stdout process = process.output

stderr :: Process -> Handle
stderr process = process.errors

closedInput :: Either Error a
closedInput = Left (Error.ProtocolViolation "native runtime input is closed")

write :: Process -> ByteString -> IO (Either Error ())
write process bytes = readIORef process.inputOpen >>= attempt
  where
    attempt open
      | open = do
          written <- try (ByteString.hPut process.input bytes >> hFlush process.input)
          pure (either (\(_ :: IOException) -> closedInput) Right written)
      | otherwise = pure closedInput

closeStdin :: Process -> IO ()
closeStdin process = do
  wasOpen <- atomicModifyIORef' process.inputOpen (False,)
  when wasOpen (quietly (hClose process.input))

awaitExit :: Process -> IO (Either Error Int)
awaitExit process = do
  status <- mask $ \restore -> do
    exited <- restore (waitForProcess process.handle)
    reap process
    pure exited
  pure $ case status of
    ExitSuccess -> Right 0
    ExitFailure code
      | code > 0 -> Right code
      | otherwise -> Left Error.ProcessTerminated

awaitSuccess :: Process -> IO (Either Error ())
awaitSuccess process = do
  exited <- awaitExit process
  pure $ case exited of
    Right 0 -> Right ()
    Right code -> Left (Error.ProcessFailed code)
    Left failure -> Left failure
