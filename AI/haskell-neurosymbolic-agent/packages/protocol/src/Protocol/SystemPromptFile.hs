module Protocol.SystemPromptFile
  ( unreadable
  , decode
  ) where

import Chat.Prompt qualified as Prompt
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8')
import Kernel.Error (Error)
import Kernel.Error qualified as Error

unreadable :: FilePath -> Text -> Error
unreadable location reason =
  Error.InvalidInput ("Could not use " <> Text.pack location <> ": " <> reason)

decode :: FilePath -> ByteString -> Either Error (Maybe Text)
decode location bytes =
  first (const (unreadable location "the file is not valid UTF-8")) (decodeUtf8' bytes)
    >>= validated . Text.strip
  where
    validated trimmed
      | Text.null trimmed = Right Nothing
      | otherwise =
          Just
            <$> first (unreadable location . Error.toMessage) (Prompt.validateSystemPrompt trimmed)
