module Protocol.RuntimeEnvironment
  ( removedVariables
  , providedVariables
  , prepare
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider

removedVariables :: Provider -> [Text]
removedVariables = \case
  Provider.Claude ->
    [ "ANTHROPIC_API_KEY"
    , "ANTHROPIC_AUTH_TOKEN"
    , "CLAUDE_CODE_OAUTH_TOKEN"
    , "ANTHROPIC_BASE_URL"
    , "CLAUDE_CODE_USE_BEDROCK"
    , "CLAUDE_CODE_USE_VERTEX"
    , "CLAUDE_CODE_USE_FOUNDRY"
    ]
  Provider.Codex ->
    ["OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_ACCESS_TOKEN", "OPENAI_BASE_URL"]
  Provider.Antigravity ->
    [ "GEMINI_API_KEY"
    , "GOOGLE_API_KEY"
    , "GOOGLE_APPLICATION_CREDENTIALS"
    , "GOOGLE_CLOUD_PROJECT"
    , "GOOGLE_CLOUD_LOCATION"
    , "GOOGLE_GENAI_USE_VERTEXAI"
    ]

providedVariables :: Provider -> Text -> [(Text, Text)]
providedVariables provider home = case provider of
  Provider.Claude ->
    [ ("CLAUDE_CONFIG_DIR", home)
    , ("DISABLE_AUTOUPDATER", "1")
    , ("DISABLE_UPDATES", "1")
    ]
  Provider.Codex -> [("CODEX_HOME", home)]
  Provider.Antigravity -> []

sameName :: Text -> Text -> Bool
sameName left right = Text.toLower left == Text.toLower right

prepare :: Provider -> Text -> [(Text, Text)] -> [(Text, Text)]
prepare provider home inherited = filter kept inherited <> provided
  where
    provided = providedVariables provider home
    replaced = removedVariables provider <> map fst provided
    kept (name, _) = not (any (sameName name) replaced)
