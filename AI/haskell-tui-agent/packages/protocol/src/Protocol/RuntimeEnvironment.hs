module Protocol.RuntimeEnvironment
  ( removedVariables
  , passedVariables
  , passedPrefixes
  , passVariable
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
    , "ANTHROPIC_CUSTOM_HEADERS"
    , "ANTHROPIC_BEDROCK_BASE_URL"
    , "ANTHROPIC_VERTEX_BASE_URL"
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

passedVariables :: [Text]
passedVariables =
  [ "PATH"
  , "HOME"
  , "USER"
  , "LOGNAME"
  , "SHELL"
  , "PWD"
  , "LANG"
  , "LANGUAGE"
  , "TZ"
  , "TERM"
  , "COLORTERM"
  , "TMPDIR"
  , "TMP"
  , "TEMP"
  , "DISPLAY"
  , "WAYLAND_DISPLAY"
  , "SSH_AUTH_SOCK"
  , "HTTP_PROXY"
  , "HTTPS_PROXY"
  , "ALL_PROXY"
  , "NO_PROXY"
  , "SSL_CERT_FILE"
  , "SSL_CERT_DIR"
  , "NODE_EXTRA_CA_CERTS"
  , "PATHEXT"
  , "COMSPEC"
  , "SYSTEMROOT"
  , "SYSTEMDRIVE"
  , "WINDIR"
  , "USERPROFILE"
  , "USERNAME"
  , "USERDOMAIN"
  , "HOMEDRIVE"
  , "HOMEPATH"
  , "APPDATA"
  , "LOCALAPPDATA"
  , "PROGRAMDATA"
  , "PROGRAMFILES"
  , "PROGRAMFILES(X86)"
  , "COMMONPROGRAMFILES"
  , "NUMBER_OF_PROCESSORS"
  , "PROCESSOR_ARCHITECTURE"
  , "OS"
  ]

passedPrefixes :: [Text]
passedPrefixes = ["LC_", "XDG_"]

passVariable :: Text
passVariable = "HASKELL_AGENT_PASS_ENV"

requestedVariables :: [(Text, Text)] -> [Text]
requestedVariables inherited =
  [ name
  | (variable, value) <- inherited
  , variable == passVariable
  , name <- map Text.strip (Text.splitOn "," value)
  , not (Text.null name)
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
    passed = passedVariables <> requestedVariables inherited
    allowed name =
      any (sameName name) passed
        || any (`Text.isPrefixOf` Text.toUpper name) passedPrefixes
    kept (name, _) = allowed name && not (any (sameName name) replaced)
