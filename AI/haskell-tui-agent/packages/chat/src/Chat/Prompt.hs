module Chat.Prompt
  ( Options (..)
  , Prompt (..)
  , defaultOptions
  , maxTextBytes
  , maxSessionIdBytes
  , validate
  ) where

import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy (CodexPolicy)
import Chat.CodexPolicy qualified as CodexPolicy
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error

data Options = Options
  { model :: Maybe Text
  , claudePermissionMode :: ClaudePermissionMode
  , codexPolicy :: CodexPolicy
  }
  deriving stock (Eq, Show)

data Prompt = Prompt
  { text :: Text
  , sessionId :: Maybe Text
  , options :: Options
  }
  deriving stock (Eq, Show)

defaultOptions :: Options
defaultOptions =
  Options
    { model = Nothing
    , claudePermissionMode = ClaudePermissionMode.Default
    , codexPolicy = CodexPolicy.default_
    }

maxTextBytes :: Int
maxTextBytes = 256 * 1024

maxSessionIdBytes :: Int
maxSessionIdBytes = 512

maxModelBytes :: Int
maxModelBytes = 256

isBlank :: Text -> Bool
isBlank = Text.all (`elem` [' ', '\t', '\n', '\r', '\f'])

validText :: Text -> Bool
validText text = not (isBlank text) && lengthWord8 text <= maxTextBytes

isArgumentCharacter :: Char -> Bool
isArgumentCharacter character = character > ' ' && character /= '\DEL'

validArgument :: Int -> Maybe Text -> Bool
validArgument maxBytes = \case
  Nothing -> True
  Just value ->
    not (Text.null value)
      && lengthWord8 value <= maxBytes
      && not ("-" `Text.isPrefixOf` value)
      && Text.all isArgumentCharacter value

validSessionId :: Maybe Text -> Bool
validSessionId = validArgument maxSessionIdBytes

validModel :: Maybe Text -> Bool
validModel = validArgument maxModelBytes

validate :: Prompt -> Either Error Prompt
validate prompt
  | not (validText prompt.text) =
      Left (Error.InvalidInput "Message must contain 1–262144 bytes of nonempty text")
  | not (validSessionId prompt.sessionId) =
      Left (Error.InvalidInput "Invalid session ID")
  | not (validModel prompt.options.model) =
      Left (Error.InvalidInput "Invalid model ID")
  | otherwise = Right prompt
