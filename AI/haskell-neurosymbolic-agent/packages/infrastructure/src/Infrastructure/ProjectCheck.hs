module Infrastructure.ProjectCheck
  ( Settings (..)
  , defaultTimeout
  , make
  ) where

import Application.Roles.Checker (Checker (Checker))
import Application.Roles.Checker qualified as Checker
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT)
import Data.Bifunctor (bimap, first)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import GHC.Clock (getMonotonicTime)
import Infrastructure.Executable qualified as Executable
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Operation qualified as Operation
import Infrastructure.Process qualified as Process
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.Bubblewrap qualified as Bubblewrap
import Protocol.RuntimeEnvironment qualified as RuntimeEnvironment
import Reasoning.ProjectCheck (Command, Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import System.Directory (canonicalizePath, doesDirectoryExist)
import System.Environment (getEnvironment)

data Settings = Settings
  { cwd :: FilePath
  , timeout :: Double
  , sandbox :: Maybe String
  }
  deriving stock (Eq, Show)

defaultTimeout :: Double
defaultTimeout = 600

maxLineBytes :: Int
maxLineBytes = 1024 * 1024

keptLines :: Int
keptLines = 4 * ProjectCheck.maxOutputLines

describe :: Command -> Error -> Error
describe command = \case
  Error.RuntimeNotFound _ ->
    Error.InvalidInput
      ("The check program " <> ProjectCheck.program command <> " was not found on PATH")
  Error.RuntimeStartFailed reason ->
    Error.InvalidInput ("The check command could not be started: " <> reason)
  Error.ProtocolViolation _ ->
    Error.InvalidInput "The check command printed a line that is too long to read"
  Error.ProcessTerminated -> Error.InvalidInput "The check command was terminated by a signal"
  failure -> failure

collect :: LineChannel -> IO (Either Error [Text])
collect channel = gather [] (2 :: Int)
  where
    gather held open
      | open == 0 = pure (Right (reverse held))
      | otherwise = do
          item <- LineChannel.next channel
          case item of
            LineChannel.Line _ line -> gather (take keptLines (decodeUtf8Lenient line : held)) open
            LineChannel.Closed _ -> gather held (open - 1)
            LineChannel.Failed failure -> pure (Left failure)

type Launcher = FilePath -> [String] -> (FilePath, [String])

refusal :: String -> Text -> Error
refusal name reason =
  Error.InvalidInput
    ( Text.pack name
        <> " "
        <> reason
        <> ", and the command is not run without a sandbox. Install bubblewrap, or set "
        <> "HASKELL_AGENT_SANDBOX=off to run it as you"
    )

probeSeconds :: Double
probeSeconds = 10

confine :: Settings -> [(String, String)] -> IO (Either Error Launcher)
confine settings environment = case settings.sandbox of
  Nothing -> pure (Right (,))
  Just name -> runExceptT $ do
    bubblewrap <-
      ExceptT
        (first (const (refusal name "was not found")) <$> Executable.resolve environment name)
    home <- lift (traverse canonicalizePath (lookup "HOME" environment) >>= existing)
    directory <- lift (canonicalizePath settings.cwd)
    let wrapped program arguments =
          ( bubblewrap
          , map Text.unpack $
              Bubblewrap.workspace
                (Text.pack <$> home)
                (Text.pack directory)
                (Text.pack program)
                (map Text.pack arguments)
          )
    started <- lift (probe (wrapped bubblewrap ["--version"]))
    verify name wrapped started
  where
    verify name launcher started
      | started = pure launcher
      | otherwise = ExceptT (pure (Left (refusal name "could not start a sandbox")))
    existing = \case
      Just path -> keep path <$> doesDirectoryExist path
      Nothing -> pure Nothing
    keep path found
      | found = Just path
      | otherwise = Nothing
    probe (executable, arguments) = do
      ended <- Operation.run probeSeconds $ \scope -> runExceptT $ do
        process <-
          ExceptT
            ( Process.spawn
                scope
                Process.Spec {executable, arguments, cwd = settings.cwd, environment}
            )
        lift (Process.closeStdin process)
        channel <- lift (LineChannel.start scope maxLineBytes (const False) process)
        _ <- ExceptT (collect channel)
        ExceptT (Process.awaitExit process)
      pure (ended == Right 0)

execute :: Settings -> Command -> IO (Either Error (Int, [Text]))
execute settings command = do
  inherited <- getEnvironment
  let environment =
        map (bimap Text.unpack Text.unpack) $
          RuntimeEnvironment.reduced (map (bimap Text.pack Text.pack) inherited)
  Operation.run settings.timeout $ \scope -> runExceptT $ do
    program <-
      ExceptT (Executable.resolve environment (Text.unpack (ProjectCheck.program command)))
    launcher <- ExceptT (confine settings environment)
    let (executable, arguments) =
          launcher program (map Text.unpack (ProjectCheck.arguments command))
    process <-
      ExceptT
        ( Process.spawn
            scope
            Process.Spec
              { executable
              , arguments
              , cwd = settings.cwd
              , environment
              }
        )
    lift (Process.closeStdin process)
    channel <- lift (LineChannel.start scope maxLineBytes (const True) process)
    output <- ExceptT (collect channel)
    status <- ExceptT (Process.awaitExit process)
    pure (status, output)

check :: Settings -> Command -> IO (Either Error Run)
check settings command = do
  started <- getMonotonicTime
  finished <- execute settings command
  ended <- getMonotonicTime
  let seconds = round (ended - started)
  pure $ case finished of
    Left Error.TimedOut -> Right Run {ending = ProjectCheck.Expired, seconds, output = []}
    Left failure -> Left (describe command failure)
    Right (status, output) -> Right Run {ending = ProjectCheck.Exited status, seconds, output}

make :: Settings -> Checker IO
make settings = Checker {run = check settings}
