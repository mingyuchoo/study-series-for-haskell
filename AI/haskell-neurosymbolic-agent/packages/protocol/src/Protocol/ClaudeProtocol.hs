module Protocol.ClaudeProtocol
  ( Message (..)
  , statusArguments
  , loginArguments
  , logoutArguments
  , models
  , emptyMcpConfig
  , turnArguments
  , parseAuthStatus
  , decode
  , initializeRequest
  , userMessage
  , permissionResponse
  , unsupportedControlResponse
  ) where

import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (Null, String), object)
import Data.Aeson.Key qualified as Key
import Data.ByteString (ByteString)
import Data.Foldable (find)
import Data.Maybe (fromMaybe, mapMaybe, maybeToList)
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model)
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.JsonAccess
  ( bool
  , equalsString
  , items
  , member
  , path
  , requiredString
  , string
  )
import Protocol.JsonAccess qualified as Json
import Protocol.JsonLine qualified as JsonLine
import Protocol.QuestionCodec qualified as QuestionCodec

data Message
  = Initialized
  | SessionStarted Text
  | TextDelta Text
  | ToolActivities [ToolActivity]
  | PermissionRequest {requestId :: Value, input :: Value, interaction :: Interaction.Request}
  | UnsupportedControlRequest Value
  | Completed {sessionId :: Text, result :: Maybe Text}
  | Failed Text
  | Ignored
  deriving stock (Eq, Show)

statusArguments :: [Text]
statusArguments = ["auth", "status", "--json"]

loginArguments :: [Text]
loginArguments = ["auth", "login"]

logoutArguments :: [Text]
logoutArguments = ["auth", "logout"]

models :: [Model]
models = map Model.ofAlias ["sonnet", "opus", "haiku"]

emptyMcpConfig :: Value
emptyMcpConfig = object [("mcpServers", object [])]

questionTool :: Text
questionTool = "AskUserQuestion"

optionalFlag :: Text -> Maybe Text -> [Text]
optionalFlag flag = \case
  Just value -> [flag, value]
  Nothing -> []

appendSystemPrompt :: Maybe Text -> [Text]
appendSystemPrompt = \case
  Just text -> ["--append-system-prompt=" <> text]
  Nothing -> []

skipPermissionsFlag :: ClaudePermissionMode -> [Text]
skipPermissionsFlag = \case
  ClaudePermissionMode.BypassPermissions -> ["--allow-dangerously-skip-permissions"]
  _ -> []

turnArguments :: Text -> Prompt -> [Text]
turnArguments mcpConfig prompt =
  [ "-p"
  , "--output-format"
  , "stream-json"
  , "--verbose"
  , "--include-partial-messages"
  , "--input-format"
  , "stream-json"
  , "--permission-prompt-tool"
  , "stdio"
  , "--settings"
  , "{\"disableAllHooks\":true}"
  , "--setting-sources"
  , "user"
  , "--strict-mcp-config"
  , "--mcp-config"
  , mcpConfig
  , "--permission-mode"
  , ClaudePermissionMode.toText mode
  ]
    <> skipPermissionsFlag mode
    <> optionalFlag "--model" prompt.options.model
    <> optionalFlag "--resume" prompt.sessionId
    <> appendSystemPrompt (Prompt.instructions prompt.options)
  where
    mode = prompt.options.claudePermissionMode

authStatusOfJson :: Value -> Either Error AuthStatus
authStatusOfJson json = case bool (member "loggedIn" json) of
  Nothing -> Error.violation "Claude auth status has no loggedIn field"
  Just authenticated ->
    Right
      AuthStatus
        { authenticated
        , account = string (member "email" json)
        , authMethod = string (member "authMethod" json)
        }

acceptedExitCode :: AuthStatus -> Int -> Bool
acceptedExitCode status exitCode =
  exitCode == 0 || (not status.authenticated && exitCode == 1)

parseAuthStatus :: ByteString -> Int -> Either Error AuthStatus
parseAuthStatus output exitCode = case JsonLine.decode output of
  Left _ -> Error.violation "Claude auth status did not return valid JSON"
  Right json -> authStatusOfJson json >>= accepted
  where
    accepted status
      | acceptedExitCode status exitCode = Right status
      | otherwise = Left (Error.ProcessFailed exitCode)

editingTools :: [Text]
editingTools = ["Edit", "Write", "MultiEdit", "NotebookEdit"]

inspectingTools :: [Text]
inspectingTools =
  [ "Read"
  , "Grep"
  , "Glob"
  , "LS"
  , "NotebookRead"
  , "WebFetch"
  , "WebSearch"
  , "TodoWrite"
  , "BashOutput"
  , "TaskOutput"
  , "ToolSearch"
  , "EnterPlanMode"
  , "ExitPlanMode"
  , questionTool
  ]

toolEffect :: Value -> Text -> ToolActivity.Effect
toolEffect input tool
  | tool `elem` editingTools =
      ToolActivity.Edits
        (mapMaybe (\field -> string (member field input)) ["file_path", "notebook_path"])
  | tool `elem` inspectingTools = ToolActivity.Inspects
  | otherwise = ToolActivity.Unclear

subjectFields :: [Text]
subjectFields =
  [ "command"
  , "file_path"
  , "notebook_path"
  , "pattern"
  , "url"
  , "query"
  , "path"
  , "description"
  ]

toolSubject :: Value -> Maybe Text
toolSubject input =
  find (not . Text.null) (mapMaybe (\field -> string (member field input)) subjectFields)

shellTool :: Text
shellTool = "Bash"

toolCommand :: Value -> Text -> Maybe Text
toolCommand input tool
  | tool == shellTool = string (member "command" input)
  | otherwise = Nothing

toolOutput :: Value -> Maybe Text
toolOutput content = case string content of
  Just whole -> Just whole
  Nothing -> case mapMaybe (string . member "text") (items content) of
    [] -> Nothing
    parts -> Just (Text.intercalate "\n" parts)

toolUse :: ToolActivity.Status -> Value -> Maybe ToolActivity
toolUse status block = do
  key <- string (member "id" block)
  pure
    ToolActivity
      { id = key
      , name
      , status
      , effect = toolEffect input <$> name
      , subject = toolSubject input
      , command = name >>= toolCommand input
      , output = Nothing
      , exit = Nothing
      }
  where
    name = string (member "name" block)
    input = member "input" block

toolResult :: Value -> Maybe ToolActivity
toolResult block = do
  key <- string (member "tool_use_id" block)
  pure
    ToolActivity
      { id = key
      , name = Nothing
      , status
      , effect = Nothing
      , subject = Nothing
      , command = Nothing
      , output = ToolActivity.Whole <$> toolOutput (member "content" block)
      , exit = Nothing
      }
  where
    status
      | bool (member "is_error" block) == Just True = ToolActivity.Failed
      | otherwise = ToolActivity.Completed

contentBlockActivity :: Value -> Maybe ToolActivity
contentBlockActivity block = case string (member "type" block) of
  Just "tool_use" -> toolUse ToolActivity.Running block
  Just "tool_result" -> toolResult block
  _ -> Nothing

messageActivities :: Value -> [ToolActivity]
messageActivities json =
  mapMaybe contentBlockActivity (items (path ["message", "content"] json))

decodeStreamEvent :: Value -> Either Error Message
decodeStreamEvent json
  | equalsString "text_delta" (path ["delta", "type"] event) =
      TextDelta <$> requiredString ["event", "delta", "text"] json
  | equalsString "content_block_start" (member "type" event)
  , equalsString "tool_use" (member "type" block) =
      Right (ToolActivities (maybeToList (toolUse ToolActivity.Pending block)))
  | otherwise = Right Ignored
  where
    event = member "event" json
    block = member "content_block" event

interactionOfPermission :: Value -> Either Error Interaction.Request
interactionOfPermission request = case string (member "tool_name" request) of
  Nothing -> Error.violation "Claude permission request has no tool_name"
  Just tool
    | tool == questionTool ->
        Interaction.Questions
          <$> QuestionCodec.decode QuestionCodec.QuestionText (member "questions" input)
    | otherwise -> Right Interaction.ToolPermission {tool, input = Json.render input}
  where
    input = member "input" request

decodeControlRequest :: Value -> Either Error Message
decodeControlRequest json
  | equalsString "can_use_tool" (member "subtype" request) = do
      interaction <- interactionOfPermission request
      pure PermissionRequest {requestId, input = member "input" request, interaction}
  | otherwise = Right (UnsupportedControlRequest requestId)
  where
    requestId = member "request_id" json
    request = member "request" json

decodeControlResponse :: Value -> Either Error Message
decodeControlResponse json
  | not (equalsString "initialize" (member "request_id" response)) = Right Ignored
  | equalsString "success" (member "subtype" response) = Right Initialized
  | otherwise = Left (Error.TurnFailed "Claude initialization failed")
  where
    response = member "response" json

failureReason :: Value -> Text
failureReason json =
  fromMaybe
    "turn limit, permission denial, or runtime error"
    (string (member "result" json))

decodeResult :: Value -> Either Error Message
decodeResult json
  | succeeded = do
      sessionId <- requiredString ["session_id"] json
      pure Completed {sessionId, result = string (member "result" json)}
  | otherwise = Right (Failed (failureReason json))
  where
    succeeded =
      bool (member "is_error" json) /= Just True
        && equalsString "success" (member "subtype" json)

decodeSystem :: Value -> Either Error Message
decodeSystem json
  | equalsString "init" (member "subtype" json) =
      SessionStarted <$> requiredString ["session_id"] json
  | otherwise = Right Ignored

decode :: Value -> Either Error Message
decode json = case string (member "type" json) of
  Just "system" -> decodeSystem json
  Just "stream_event" -> decodeStreamEvent json
  Just "assistant" -> Right (ToolActivities (messageActivities json))
  Just "user" -> Right (ToolActivities (messageActivities json))
  Just "result" -> decodeResult json
  Just "control_request" -> decodeControlRequest json
  Just "control_response" -> decodeControlResponse json
  _ -> Right Ignored

initializeRequest :: Value
initializeRequest =
  object
    [ ("type", "control_request")
    , ("request_id", "initialize")
    , ("request", object [("subtype", "initialize"), ("hooks", object [])])
    ]

userMessage :: Text -> Value
userMessage text =
  object
    [ ("type", "user")
    , ("session_id", "")
    , ("message", object [("role", "user"), ("content", String text)])
    , ("parent_tool_use_id", Null)
    ]

allow :: Value -> Value
allow input = object [("behavior", "allow"), ("updatedInput", input)]

deny :: Value
deny =
  object
    [ ("behavior", "deny")
    , ("message", "User declined or cancelled the request")
    ]

answersJson :: [(Text, [Text])] -> Value
answersJson answers =
  object
    [(Key.fromText key, String (Text.intercalate ", " values)) | (key, values) <- answers]

decision :: Value -> Interaction.Request -> Interaction.Response -> Value
decision input request response = case (request, response) of
  (Interaction.Questions _, Interaction.Answers answers) ->
    allow (Json.withField "answers" (answersJson answers) input)
  (Interaction.Questions _, _) -> deny
  (_, Interaction.Allow) -> allow input
  _ -> deny

controlResponse :: Value -> Value
controlResponse response = object [("type", "control_response"), ("response", response)]

permissionResponse
  :: Value -> Value -> Interaction.Request -> Interaction.Response -> Value
permissionResponse requestId input request response =
  controlResponse $
    object
      [ ("subtype", "success")
      , ("request_id", requestId)
      , ("response", decision input request response)
      ]

unsupportedControlResponse :: Value -> Value
unsupportedControlResponse requestId =
  controlResponse $
    object
      [ ("subtype", "error")
      , ("request_id", requestId)
      , ("error", "Unsupported control request")
      ]
