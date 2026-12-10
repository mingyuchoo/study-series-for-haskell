module Infrastructure.Clipboard
  ( commandsForSystem
  , copy
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Encoding
import System.Exit (ExitCode (ExitSuccess))
import System.IO (hClose)
import System.Info qualified as Info
import System.Process
  ( CreateProcess (std_err, std_in, std_out)
  , StdStream (CreatePipe, NoStream)
  , createProcess
  , proc
  , waitForProcess
  )

commandsForSystem :: String -> [(String, [String])]
commandsForSystem = \case
  "darwin" -> [("pbcopy", [])]
  "mingw32" -> [("clip", [])]
  _ ->
    [ ("wl-copy", [])
    , ("xclip", ["-selection", "clipboard"])
    , ("xsel", ["--clipboard", "--input"])
    ]

runCommand :: (String, [String]) -> Text -> IO (Either Text ())
runCommand (command, arguments) text = do
  attempted <- try $ do
    (input, _, _, handle) <-
      createProcess
        (proc command arguments)
          { std_in = CreatePipe
          , std_out = NoStream
          , std_err = NoStream
          }
    case input of
      Just pipe -> do
        ByteString.hPut pipe (Encoding.encodeUtf8 text)
        hClose pipe
      Nothing -> pure ()
    waitForProcess handle
  pure $ case attempted of
    Right ExitSuccess -> Right ()
    Right code -> Left (Text.pack command <> " exited with " <> Text.pack (show code))
    Left (failure :: IOException) -> Left (Text.pack (show failure))

tryAll :: [(String, [String])] -> Text -> IO (Either Text ())
tryAll [] _ = pure (Left "no clipboard utility found")
tryAll (candidate : rest) text = do
  outcome <- runCommand candidate text
  case outcome of
    Right () -> pure (Right ())
    Left reason -> case rest of
      [] -> pure (Left reason)
      _ -> tryAll rest text

copy :: Text -> IO (Either Text ())
copy = tryAll (commandsForSystem Info.os)
