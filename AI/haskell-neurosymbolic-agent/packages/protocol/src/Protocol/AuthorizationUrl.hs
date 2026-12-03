module Protocol.AuthorizationUrl
  ( claudeLoginUrl
  , validateCodexUrl
  ) where

import Control.Monad (guard)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error

data Origin = Origin
  { host :: Text
  , path :: Text
  }

claudeHosts :: [Text]
claudeHosts = ["claude.com", "claude.ai", "platform.claude.com"]

codexHosts :: [Text]
codexHosts = ["auth.openai.com", "chatgpt.com"]

maxUrlBytes :: Int
maxUrlBytes = 16384

scheme :: Text
scheme = "https://"

isUrlCharacter :: Char -> Bool
isUrlCharacter character = character > ' ' && character /= '\DEL'

httpsCandidate :: Text -> Maybe Text
httpsCandidate text = case Text.breakOn scheme text of
  (_, "") -> Nothing
  (_, found)
    | Text.length candidate > Text.length scheme -> Just candidate
    | otherwise -> httpsCandidate (Text.drop (Text.length scheme) found)
    where
      candidate = Text.takeWhile isUrlCharacter found

httpsOrigin :: Text -> Maybe Origin
httpsOrigin url = do
  rest <- Text.stripPrefix scheme url
  let (authority, remainder) = Text.break (`elem` ['/', '?', '#']) rest
      (name, port) = Text.break (== ':') authority
  guard (not (Text.elem '@' authority))
  guard (port `elem` ["", ":", ":443"])
  pure Origin {host = name, path = Text.takeWhile (`notElem` ['?', '#']) remainder}

trustedOrigin :: [Text] -> Text -> Maybe Origin
trustedOrigin hosts url = do
  origin <- httpsOrigin url
  guard (origin.host `elem` hosts)
  pure origin

isClaudeLogin :: Text -> Bool
isClaudeLogin url = case trustedOrigin claudeHosts url of
  Just origin -> "oauth/authorize" `Text.isInfixOf` origin.path
  Nothing -> False

claudeLoginUrl :: Text -> Maybe Text
claudeLoginUrl line = do
  url <- httpsCandidate line
  guard (isClaudeLogin url)
  pure url

hasLineBreak :: Text -> Bool
hasLineBreak = Text.any (`elem` ['\r', '\n', '\NUL'])

validateCodexUrl :: Text -> Either Error Text
validateCodexUrl url
  | lengthWord8 url <= maxUrlBytes
  , not (hasLineBreak url)
  , Just _ <- trustedOrigin codexHosts url =
      Right url
  | otherwise = Left (Error.LoginFailed "unexpected sign-in URL origin")
