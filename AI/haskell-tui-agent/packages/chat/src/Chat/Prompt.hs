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

isBlank :: Text -> Bool
isBlank = Text.all (`elem` [' ', '\t', '\n', '\r', '\f'])

validText :: Text -> Bool
validText text = not (isBlank text) && lengthWord8 text <= maxTextBytes

validSessionId :: Maybe Text -> Bool
validSessionId = \case
  Nothing -> True
  Just identifier ->
    not (Text.null identifier) && lengthWord8 identifier <= maxSessionIdBytes

validate :: Prompt -> Either Error Prompt
validate prompt
  | not (validText prompt.text) =
      Left (Error.InvalidInput "Message must contain 1–262144 bytes of nonempty text")
  | not (validSessionId prompt.sessionId) =
      Left (Error.InvalidInput "Invalid session ID")
  | otherwise = Right prompt
