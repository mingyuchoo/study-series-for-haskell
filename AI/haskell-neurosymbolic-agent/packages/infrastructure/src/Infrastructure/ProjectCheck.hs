module Infrastructure.ProjectCheck
  ( Settings (..)
  , defaultTimeout
  , make
  ) where

import Application.Roles.Checker (Checker (Checker))
import Application.Roles.Checker qualified as Checker
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT)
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
import Reasoning.ProjectCheck (Command, Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import System.Environment (getEnvironment)

data Settings = Settings
  { cwd :: FilePath
  , timeout :: Double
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

execute :: Settings -> Command -> IO (Either Error (Int, [Text]))
execute settings command = do
  environment <- getEnvironment
  Operation.run settings.timeout $ \scope -> runExceptT $ do
    executable <-
      ExceptT (Executable.resolve environment (Text.unpack (ProjectCheck.program command)))
    process <-
      ExceptT
        ( Process.spawn
            scope
            Process.Spec
              { executable
              , arguments = map Text.unpack (ProjectCheck.arguments command)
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
