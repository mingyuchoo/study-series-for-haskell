module Infrastructure.SystemPrompt
  ( fileName
  , path
  , load
  , attach
  ) where

import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Control.Exception (IOException, try)
import Data.Bifunctor (first)
import Data.ByteString qualified as ByteString
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8')
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Directory (doesFileExist)
import System.FilePath ((</>))

fileName :: FilePath
fileName = "system-prompt.md"

path :: Profile -> FilePath
path profile = Profile.home profile </> fileName

unreadable :: FilePath -> Text -> Error
unreadable location reason =
  Error.InvalidInput ("Could not use " <> Text.pack location <> ": " <> reason)

readBytes :: FilePath -> IO (Either Error ByteString.ByteString)
readBytes location =
  first (unreadable location . Text.pack . show @IOException)
    <$> try (ByteString.readFile location)

decode :: FilePath -> ByteString.ByteString -> Either Error (Maybe Text)
decode location bytes =
  first (const (unreadable location "the file is not valid UTF-8")) (decodeUtf8' bytes)
    >>= validated . Text.strip
  where
    validated trimmed
      | Text.null trimmed = Right Nothing
      | otherwise =
          Just
            <$> first (unreadable location . Error.toMessage) (Prompt.validateSystemPrompt trimmed)

load :: Profile -> IO (Either Error (Maybe Text))
load profile = doesFileExist location >>= fetch
  where
    location = path profile
    fetch exists
      | not exists = pure (Right Nothing)
      | otherwise = (>>= decode location) <$> readBytes location

attach :: Profile -> Prompt -> IO (Either Error Prompt)
attach profile prompt =
  fmap
    ( \loaded ->
        prompt
          { Prompt.options =
              prompt.options {Prompt.systemPrompt = combine loaded prompt.options.systemPrompt}
          }
    )
    <$> load profile

combine :: Maybe Text -> Maybe Text -> Maybe Text
combine loaded given = case (loaded, given) of
  (Just profile, Just turn) -> Just (profile <> "\n\n" <> turn)
  (Nothing, turn) -> turn
  (profile, Nothing) -> profile
