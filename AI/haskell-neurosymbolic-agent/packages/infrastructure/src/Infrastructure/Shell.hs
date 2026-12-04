module Infrastructure.Shell
  ( Settings (..)
  , make
  , run
  , interactive
  ) where

import Application.Roles.Shell (Shell (Shell))
import Application.Roles.Shell qualified as Shell
import Control.Exception (IOException, try)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Operation qualified as Operation
import Infrastructure.Process qualified as Process
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Environment (getEnvironment)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.Process
  ( CreateProcess (cwd, delegate_ctlc)
  , proc
  , waitForProcess
  , withCreateProcess
  )

data Settings = Settings
  { cwd :: FilePath
  , timeout :: Double
  , program :: FilePath
  }
  deriving stock (Eq, Show)

make :: Settings -> Shell IO
make settings =
  Shell
    { run = run settings.cwd settings.timeout
    , interact = interactive settings.program settings.cwd
    }

interpreter :: FilePath
interpreter = "/bin/sh"

maxLineBytes :: Int
maxLineBytes = 1024 * 1024

describe :: Error -> Error
describe = \case
  Error.RuntimeNotFound name -> Error.InvalidInput (name <> " was not found")
  Error.RuntimeStartFailed reason ->
    Error.InvalidInput ("The command could not be started: " <> reason)
  Error.ProtocolViolation _ ->
    Error.InvalidInput "The command printed a line that is too long to read"
  Error.ProcessTerminated -> Error.InvalidInput "The command was terminated by a signal"
  failure -> failure

colourVariables :: [String]
colourVariables = ["FORCE_COLOR", "CLICOLOR_FORCE"]

coloured :: [(String, String)] -> [(String, String)]
coloured environment
  | any ((== "NO_COLOR") . fst) environment = environment
  | otherwise =
      [(name, "1") | name <- colourVariables]
        <> filter ((`notElem` colourVariables) . fst) environment

relay :: (Text -> IO ()) -> LineChannel -> IO (Either Error ())
relay emit channel = follow (2 :: Int)
  where
    follow open
      | open == 0 = pure (Right ())
      | otherwise = do
          item <- LineChannel.next channel
          case item of
            LineChannel.Line _ line -> emit (decodeUtf8Lenient line) >> follow open
            LineChannel.Closed _ -> follow (open - 1)
            LineChannel.Failed failure -> pure (Left failure)

run :: FilePath -> Double -> Text -> (Text -> IO ()) -> IO (Either Error Int)
run directory seconds command emit = do
  environment <- coloured <$> getEnvironment
  finished <- Operation.run seconds $ \scope -> runExceptT $ do
    process <-
      ExceptT
        ( Process.spawn
            scope
            Process.Spec
              { executable = interpreter
              , arguments = ["-c", Text.unpack command]
              , cwd = directory
              , environment
              }
        )
    lift (Process.closeStdin process)
    channel <- lift (LineChannel.start scope maxLineBytes (const True) process)
    ExceptT (relay emit channel)
    ExceptT (Process.awaitExit process)
  pure (either (Left . describe) Right finished)

interactive :: FilePath -> FilePath -> IO (Either Error Int)
interactive shell directory = do
  ended <-
    try $
      withCreateProcess
        (proc shell []) {cwd = Just directory, delegate_ctlc = True}
        (\_ _ _ handle -> waitForProcess handle)
  pure $ case ended of
    Left (failure :: IOException) ->
      Left (Error.InvalidInput ("The shell could not be started: " <> Text.pack (show failure)))
    Right ExitSuccess -> Right 0
    Right (ExitFailure code) -> Right code
