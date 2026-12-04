module Protocol.AntigravityProtocol
  ( Call
  , Update (..)
  , acpArguments
  , protocolVersion
  , loginMethod
  , envelope
  , initialize
  , authenticate
  , logout
  , sessionList
  , sessionOpen
  , sessionClose
  , setMode
  , setModel
  , prompt
  , withInstructions
  , initialized
  , describeError
  , accountStatus
  , sessionId
  , models
  , update
  , turnStopped
  , interactionOfRequest
  , serverResponse
  ) where

import Chat.AntigravityMode (AntigravityMode)
import Chat.AntigravityMode qualified as AntigravityMode
import Chat.Interaction qualified as Interaction
import Data.Aeson (Value (Bool, String), object)
import Data.Aeson.Key (Key)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model (Model))
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.CodexProtocol (Call (Call))
import Protocol.CodexProtocol qualified as Codex
import Protocol.JsonAccess (equalsString, items, member, path, requiredString, string)
import Protocol.JsonAccess qualified as Json

data Update
  = AgentText Text
  | Tool ToolActivity
  | Unrelated
  deriving stock (Eq, Show)

acpArguments :: Text -> [Text]
acpArguments home = ["acp", "--gemini-dir", home]

protocolVersion :: Int
protocolVersion = 1

loginMethod :: Text
loginMethod = "oauth-personal"

authRequiredCode :: Int
authRequiredCode = -32000

envelope :: Value -> Value
envelope = Json.withField "jsonrpc" "2.0"

invoke :: Text -> [(Key, Value)] -> Call
invoke method fields = Call {method, params = object fields}

initialize :: Text -> Call
initialize version =
  invoke
    "initialize"
    [ ("protocolVersion", Json.number protocolVersion)
    ,
      ( "clientCapabilities"
      , object
          [ ("fs", object [("readTextFile", Bool False), ("writeTextFile", Bool False)])
          , ("terminal", Bool False)
          ]
      )
    , ("clientInfo", object [("name", "haskell-agent"), ("version", String version)])
    ]

authenticate :: Call
authenticate = invoke "authenticate" [("methodId", String loginMethod)]

logout :: Call
logout = invoke "logout" []

sessionList :: Call
sessionList = invoke "session/list" []

sessionOpen :: Text -> Maybe Text -> Call
sessionOpen cwd = \case
  Just session -> invoke "session/resume" (("sessionId", String session) : location)
  Nothing -> invoke "session/new" location
  where
    location = [("cwd", String cwd), ("mcpServers", Json.array [])]

sessionClose :: Text -> Call
sessionClose session = invoke "session/close" [("sessionId", String session)]

setMode :: Text -> AntigravityMode -> Call
setMode session mode =
  invoke
    "session/set_mode"
    [("sessionId", String session), ("modeId", String (AntigravityMode.toText mode))]

setModel :: Text -> Text -> Call
setModel session model =
  invoke "session/set_model" [("sessionId", String session), ("modelId", String model)]

prompt :: Text -> Text -> Call
prompt session text =
  invoke
    "session/prompt"
    [ ("sessionId", String session)
    , ("prompt", Json.array [object [("type", "text"), ("text", String text)]])
    ]

withInstructions :: Maybe Text -> Text -> Text
withInstructions instructions text = case instructions of
  Nothing -> text
  Just body ->
    "<system-instructions>\n" <> body <> "\n</system-instructions>\n\n" <> text

offersLogin :: Value -> Bool
offersLogin result =
  any
    (equalsString loginMethod . member "id")
    (items (member "authMethods" result))

initialized :: Value -> Either Error ()
initialized result
  | Json.int (member "protocolVersion" result) /= Just protocolVersion =
      Error.violation "Antigravity ACP protocol version 1 is required"
  | not (offersLogin result) = Error.violation "runtime does not advertise Google login"
  | otherwise = Right ()

describeError :: Codex.RpcError -> Error
describeError failure
  | failure.code == authRequiredCode = Error.SignedOut Provider.Antigravity
  | otherwise = Codex.describeError failure

signedIn :: AuthStatus
signedIn = AuthStatus {authenticated = True, account = Nothing, authMethod = Just loginMethod}

accountStatus :: Either Codex.RpcError Value -> Either Error AuthStatus
accountStatus = \case
  Right _ -> Right signedIn
  Left failure
    | failure.code == authRequiredCode -> Right AuthStatus.signedOut
    | otherwise -> Left (describeError failure)

sessionId :: Maybe Text -> Value -> Either Error Text
sessionId requested result = case (string (member "sessionId" result), requested) of
  (Just session, _) | not (Text.null session) -> Right session
  (_, Just session) -> Right session
  _ -> requiredString ["sessionId"] result

decodeModel :: Value -> Maybe Model
decodeModel json = do
  key <- string (member "modelId" json)
  pure Model {id = key, name = fromMaybe key (string (member "name" json))}

models :: Value -> [Model]
models result =
  mapMaybe decodeModel (items (path ["models", "availableModels"] result))

toolStatus :: Value -> ToolActivity.Status
toolStatus json = case string (member "status" json) of
  Just "pending" -> ToolActivity.Pending
  Just "completed" -> ToolActivity.Completed
  Just "failed" -> ToolActivity.Failed
  _ -> ToolActivity.Running

firstString :: [Text] -> Value -> Maybe Text
firstString names json = listToMaybe (mapMaybe (\name -> string (member name json)) names)

editingKinds :: [Text]
editingKinds = ["edit", "delete", "move"]

inspectingKinds :: [Text]
inspectingKinds = ["read", "search", "think", "fetch"]

toolEffect :: Value -> Maybe ToolActivity.Effect
toolEffect json = classify <$> string (member "kind" json)
  where
    classify kind
      | kind `elem` editingKinds =
          ToolActivity.Edits (mapMaybe (string . member "path") (items (member "locations" json)))
      | kind `elem` inspectingKinds = ToolActivity.Inspects
      | otherwise = ToolActivity.Unclear

tool :: Value -> Update
tool json = case string (member "toolCallId" json) of
  Just key ->
    Tool
      ToolActivity
        { id = key
        , name = firstString ["title", "name"] json
        , status = toolStatus json
        , effect = toolEffect json
        , subject = Nothing
        , command
        , output =
            ToolActivity.Whole . commandOutput
              <$> (command *> string (path ["rawOutput", "output"] json))
        , exit = command *> Json.int (path ["rawOutput", "exit_code"] json)
        }
  Nothing -> Unrelated
  where
    command
      | equalsString shellKind (member "kind" json) =
          firstString ["CommandLine", "command"] (member "rawInput" json)
      | otherwise = Nothing

shellKind :: Text
shellKind = "execute"

outputHeading :: Text
outputHeading = "Command output:\n"

commandOutput :: Text -> Text
commandOutput reported = case Text.breakOn outputHeading reported of
  (_, found)
    | Text.null found -> reported
    | otherwise -> Text.drop (Text.length outputHeading) found

agentText :: Value -> Update
agentText json = case (string (member "type" content), string (member "text" content)) of
  (Just "text", Just text) -> AgentText text
  _ -> Unrelated
  where
    content = member "content" json

update :: Text -> Call -> Update
update session call
  | call.method /= "session/update" || not (equalsString session (member "sessionId" params)) =
      Unrelated
  | otherwise = case string (member "sessionUpdate" change) of
      Just "agent_message_chunk" -> agentText change
      Just "tool_call" -> tool change
      Just "tool_call_update" -> tool change
      _ -> Unrelated
  where
    params = call.params
    change = member "update" params

turnStopped :: Value -> Either Error ()
turnStopped result = case string (member "stopReason" result) of
  Just "end_turn" -> Right ()
  Just reason -> Left (Error.TurnFailed ("Antigravity turn stopped: " <> reason))
  Nothing -> Error.violation "session/prompt returned no stop reason"

permissionRequest :: Text
permissionRequest = "session/request_permission"

interactionOfRequest :: Call -> Maybe Interaction.Request
interactionOfRequest call
  | call.method /= permissionRequest = Nothing
  | otherwise = case string (member "kind" toolCall) of
      Just "execute" -> Just Interaction.CommandApproval {command = title, reason = Nothing}
      _ ->
        Just
          Interaction.ToolPermission
            { tool = fromMaybe "tool" (firstString ["name", "kind"] toolCall)
            , input = fromMaybe "" title
            }
  where
    toolCall = member "toolCall" call.params
    title = firstString ["title", "name"] toolCall

optionOfKind :: Text -> Call -> Maybe Text
optionOfKind kind call =
  listToMaybe
    [ key
    | option <- items (member "options" call.params)
    , equalsString kind (member "kind" option)
    , Just key <- [string (member "optionId" option)]
    ]

outcome :: [(Key, Value)] -> Value
outcome fields = object [("outcome", object fields)]

cancelled :: Value
cancelled = outcome [("outcome", "cancelled")]

selected :: Text -> Call -> Value
selected kind call = case optionOfKind kind call of
  Just key -> outcome [("outcome", "selected"), ("optionId", String key)]
  Nothing -> cancelled

serverResponse :: Call -> Interaction.Response -> Value
serverResponse call = \case
  Interaction.Allow -> selected "allow_once" call
  Interaction.Deny -> selected "reject_once" call
  Interaction.Answers _ -> selected "reject_once" call
  Interaction.Cancelled -> cancelled
