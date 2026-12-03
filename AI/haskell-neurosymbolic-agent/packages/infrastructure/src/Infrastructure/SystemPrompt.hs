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
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Kernel.Error (Error)
import Protocol.SystemPromptFile qualified as SystemPromptFile
import System.Directory (doesFileExist)
import System.FilePath ((</>))

fileName :: FilePath
fileName = "system-prompt.md"

path :: Profile -> FilePath
path profile = Profile.home profile </> fileName

readBytes :: FilePath -> IO (Either Error ByteString.ByteString)
readBytes location =
  first (SystemPromptFile.unreadable location . Text.pack . show @IOException)
    <$> try (ByteString.readFile location)

load :: Profile -> IO (Either Error (Maybe Text))
load profile = doesFileExist location >>= fetch
  where
    location = path profile
    fetch exists
      | not exists = pure (Right Nothing)
      | otherwise = (>>= SystemPromptFile.decode location) <$> readBytes location

attach :: Profile -> Prompt -> IO (Either Error Prompt)
attach profile prompt = fmap (`Prompt.withStandingInstructions` prompt) <$> load profile
