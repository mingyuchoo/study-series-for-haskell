{-@ LIQUID "--no-totality" @-}
module Chat.Prompt
  ( Options (..)
  , Prompt (..)
  , defaultOptions
  , instructions
  , withStandingInstructions
  , maxTextBytes
  , maxSessionIdBytes
  , maxSystemPromptBytes
  , validate
  , validateSystemPrompt
  ) where

import Chat.AntigravityMode (AntigravityMode)
import Chat.AntigravityMode qualified as AntigravityMode
import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy (CodexPolicy)
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error

data Options = Options
  { model :: Maybe Text
  , claudePermissionMode :: ClaudePermissionMode
  , codexPolicy :: CodexPolicy
  , antigravityMode :: AntigravityMode
  , systemPrompt :: Maybe Text
  , replyFormat :: ReplyFormat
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
    , antigravityMode = AntigravityMode.Default
    , systemPrompt = Nothing
    , replyFormat = ReplyFormat.Markdown
    }

instructions :: Options -> Maybe Text
instructions options = case (options.systemPrompt, ReplyFormat.instruction options.replyFormat) of
  (Just custom, Just format) -> Just (custom <> "\n\n" <> format)
  (custom, Nothing) -> custom
  (Nothing, format) -> format

withStandingInstructions :: Maybe Text -> Prompt -> Prompt
withStandingInstructions standing prompt =
  prompt {options = prompt.options {systemPrompt = combined}}
  where
    combined = case (standing, prompt.options.systemPrompt) of
      (Just profile, Just turn) -> Just (profile <> "\n\n" <> turn)
      (Nothing, turn) -> turn
      (profile, Nothing) -> profile

maxTextBytes :: Int
maxTextBytes = 256 * 1024

maxSessionIdBytes :: Int
maxSessionIdBytes = 512

maxModelBytes :: Int
maxModelBytes = 256

maxSystemPromptBytes :: Int
maxSystemPromptBytes = 64 * 1024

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

validateSystemPrompt :: Text -> Either Error Text
validateSystemPrompt text
  | isBlank text = Left (Error.InvalidInput "System prompt must contain nonempty text")
  | lengthWord8 text > maxSystemPromptBytes =
      Left (Error.InvalidInput "System prompt must be at most 65536 bytes")
  | Text.any (== '\NUL') text =
      Left (Error.InvalidInput "System prompt must not contain NUL characters")
  | otherwise = Right text

validate :: Prompt -> Either Error Prompt
validate prompt
  | not (validText prompt.text) =
      Left (Error.InvalidInput "Message must contain 1–262144 bytes of nonempty text")
  | not (validSessionId prompt.sessionId) =
      Left (Error.InvalidInput "Invalid session ID")
  | not (validModel prompt.options.model) =
      Left (Error.InvalidInput "Invalid model ID")
  | Just failure <- systemPromptError prompt.options.systemPrompt = Left failure
  | otherwise = Right prompt
  where
    systemPromptError = either Just (const Nothing) . traverse validateSystemPrompt
