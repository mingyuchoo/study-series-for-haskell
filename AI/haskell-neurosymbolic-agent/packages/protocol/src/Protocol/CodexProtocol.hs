module Protocol.CodexProtocol
  ( Call (..)
  , RpcError (..)
  , Incoming (..)
  , Login (..)
  , LoginProgress (..)
  , ModelPage (..)
  , TurnEvent (..)
  , appServerArguments
  , maxModels
  , classify
  , request
  , notification
  , resultResponse
  , methodNotSupported
  , describeError
  , initialize
  , initialized
  , accountRead
  , loginStart
  , logout
  , modelList
  , threadOpen
  , turnStart
  , accountStatus
  , loginStarted
  , loginProgress
  , modelPage
  , nextCursor
  , threadId
  , turnId
  , turnEvent
  , interactionOfRequest
  , serverResponse
  ) where

import Chat.CodexPolicy qualified as CodexPolicy
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (Array, Bool, Null, Object, String), object)
import Data.Aeson.Key qualified as Key
import Data.Foldable (find)
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model (Model))
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.AuthorizationUrl qualified as AuthorizationUrl
import Protocol.JsonAccess
  ( bool
  , equalsString
  , isNull
  , items
  , list
  , member
  , path
  , requiredString
  , string
  )
import Protocol.JsonAccess qualified as Json
import Protocol.QuestionCodec qualified as QuestionCodec

data Call = Call
  { method :: Text
  , params :: Value
  }
  deriving stock (Eq, Show)

data RpcError = RpcError
  { code :: Int
  , message :: Text
  }
  deriving stock (Eq, Show)

data Incoming
  = Response {id :: Int, outcome :: Either RpcError Value}
  | Notification Call
  | ServerRequest {requestId :: Value, call :: Call}
  deriving stock (Eq, Show)

data Login = Login
  { loginId :: Text
  , url :: Text
  , userCode :: Maybe Text
  }
  deriving stock (Eq, Show)

data LoginProgress = Waiting | Succeeded | Rejected Text
  deriving stock (Eq, Show)

data ModelPage = ModelPage
  { models :: [Model]
  , nextCursor :: Maybe Text
  }
  deriving stock (Eq, Show)

data TurnEvent
  = AgentText Text
  | Tool ToolActivity
  | TurnCompleted
  | TurnFailed Text
  | Unrelated
  deriving stock (Eq, Show)

appServerArguments :: [Text]
appServerArguments = ["app-server", "--listen", "stdio://"]

maxModels :: Int
maxModels = 10000

internalErrorCode :: Int
internalErrorCode = -32603

methodNotFoundCode :: Int
methodNotFoundCode = -32601

rpcError :: Value -> RpcError
rpcError json =
  RpcError
    { code = fromMaybe internalErrorCode (Json.int (member "code" json))
    , message = fromMaybe "unknown error" (string (member "message" json))
    }

responseOutcome :: Value -> Either Error (Either RpcError Value)
responseOutcome json = case (member "error" json, member "result" json) of
  (failure@(Object _), _) -> Right (Left (rpcError failure))
  (_, Null) -> Error.violation "RPC response has no result"
  (_, result) -> Right (Right result)

classifyResponse :: Value -> Value -> Either Error Incoming
classifyResponse identifier json = case Json.int identifier of
  Just number -> do
    outcome <- responseOutcome json
    pure Response {id = number, outcome}
  Nothing -> Error.violation "unexpected RPC response id"

classify :: Value -> Either Error Incoming
classify json = case string (member "method" json) of
  Just method
    | isNull identifier -> Right (Notification call)
    | otherwise -> Right ServerRequest {requestId = identifier, call}
    where
      call = Call {method, params = member "params" json}
  Nothing
    | isNull identifier -> Error.violation "RPC message has neither id nor method"
    | otherwise -> classifyResponse identifier json
  where
    identifier = member "id" json

request :: Int -> Call -> Value
request identifier call =
  object
    [ ("id", Json.number identifier)
    , ("method", String call.method)
    , ("params", call.params)
    ]

notification :: Call -> Value
notification call = object [("method", String call.method), ("params", call.params)]

resultResponse :: Value -> Value -> Value
resultResponse identifier result = object [("id", identifier), ("result", result)]

methodNotSupported :: Value -> Value
methodNotSupported identifier =
  object
    [ ("id", identifier)
    ,
      ( "error"
      , object
          [ ("code", Json.number methodNotFoundCode)
          , ("message", "Client method is not supported")
          ]
      )
    ]

describeError :: RpcError -> Error
describeError failure =
  Error.ProtocolViolation
    ("native RPC error " <> Text.pack (show failure.code) <> ": " <> failure.message)

initialize :: Text -> Call
initialize version =
  Call
    { method = "initialize"
    , params =
        object
          [
            ( "clientInfo"
            , object
                [ ("name", "haskell_agent")
                , ("title", "Haskell Agent")
                , ("version", String version)
                ]
            )
          ]
    }

initialized :: Call
initialized = Call {method = "initialized", params = object []}

accountRead :: Call
accountRead = Call {method = "account/read", params = object [("refreshToken", Bool True)]}

loginType :: Bool -> Text
loginType deviceCode
  | deviceCode = "chatgptDeviceCode"
  | otherwise = "chatgpt"

loginStart :: Bool -> Call
loginStart deviceCode =
  Call
    { method = "account/login/start"
    , params = object [("type", String (loginType deviceCode))]
    }

logout :: Call
logout = Call {method = "account/logout", params = object []}

modelList :: Maybe Text -> Call
modelList cursor =
  Call
    { method = "model/list"
    , params = object [("cursor", Json.optionalString cursor), ("limit", Json.number 100)]
    }

optionalField :: Key.Key -> Maybe Text -> [(Key.Key, Value)]
optionalField name = \case
  Just value -> [(name, String value)]
  Nothing -> []

threadOpen :: Text -> Prompt -> Call
threadOpen cwd prompt =
  Call
    { method
    , params =
        object $
          [ ("cwd", String cwd)
          , ("approvalPolicy", String (CodexPolicy.approvalToText policy.approval))
          , ("sandbox", String (CodexPolicy.sandboxToText policy.sandbox))
          ]
            <> optionalField "model" prompt.options.model
            <> optionalField "threadId" prompt.sessionId
            <> optionalField "developerInstructions" (Prompt.instructions prompt.options)
    }
  where
    policy = prompt.options.codexPolicy
    method
      | isJust prompt.sessionId = "thread/resume"
      | otherwise = "thread/start"

turnStart :: Text -> Text -> Call
turnStart thread text =
  Call
    { method = "turn/start"
    , params =
        object
          [ ("threadId", String thread)
          , ("input", Json.array [object [("type", "text"), ("text", String text)]])
          ]
    }

accountStatus :: Value -> Either Error AuthStatus
accountStatus result = case member "account" result of
  Null -> Right AuthStatus.signedOut
  account@(Object _) ->
    Right
      AuthStatus
        { authenticated = True
        , account = string (member "email" account)
        , authMethod = string (member "type" account)
        }
  _ -> Error.violation "account/read returned an invalid account"

loginUrl :: Bool -> Value -> Either Error Text
loginUrl deviceCode result =
  requiredString [field] result
    >>= AuthorizationUrl.validateCodexUrl
  where
    field
      | deviceCode = "verificationUrl"
      | otherwise = "authUrl"

loginStarted :: Bool -> Value -> Either Error Login
loginStarted deviceCode result = do
  loginId <- requiredString ["loginId"] result
  url <- loginUrl deviceCode result
  pure Login {loginId, url, userCode = string (member "userCode" result)}

loginProgress :: Text -> Call -> LoginProgress
loginProgress login call
  | call.method /= "account/login/completed"
      || not (equalsString login (member "loginId" params)) =
      Waiting
  | bool (member "success" params) == Just True = Succeeded
  | otherwise =
      Rejected (fromMaybe "login was not approved" (string (member "error" params)))
  where
    params = call.params

decodeModel :: Value -> Either Error Model
decodeModel json = do
  key <- requiredString ["id"] json
  pure Model {id = key, name = fromMaybe key (string (member "displayName" json))}

modelPage :: Value -> Either Error ModelPage
modelPage result = case list (member "data" result) of
  Nothing -> Error.violation "model/list has no data array"
  Just entries -> do
    models <- traverse decodeModel entries
    pure ModelPage {models, nextCursor = string (member "nextCursor" result)}

nextCursor :: Maybe Text -> Int -> ModelPage -> Either Error (Maybe Text)
nextCursor current collected page = case page.nextCursor of
  Nothing -> Right Nothing
  Just next
    | Just next == current || collected >= maxModels ->
        Error.violation "invalid model pagination"
    | otherwise -> Right (Just next)

threadId :: Value -> Either Error Text
threadId = requiredString ["thread", "id"]

turnId :: Value -> Either Error Text
turnId = requiredString ["turn", "id"]

shellKind :: Text
shellKind = "commandExecution"

toolKinds :: [Text]
toolKinds =
  [ shellKind
  , "fileChange"
  , "mcpToolCall"
  , "dynamicToolCall"
  , "webSearch"
  , "imageGeneration"
  , "imageView"
  , "contextCompaction"
  , "plan"
  , "collabAgentToolCall"
  , "subAgentActivity"
  ]

toolStatus :: Bool -> Value -> ToolActivity.Status
toolStatus completed item = case string (member "status" item) of
  Just "inProgress" -> ToolActivity.Running
  Just "in_progress" -> ToolActivity.Running
  Just "completed" -> ToolActivity.Completed
  Just "failed" -> ToolActivity.Failed
  Just "declined" -> ToolActivity.Failed
  _
    | completed -> ToolActivity.Completed
    | otherwise -> ToolActivity.Running

toolName :: Text -> Value -> Text
toolName kind item = case (string (member "command" item), string (member "tool" item)) of
  (Just command, _) -> command
  (Nothing, Just tool) -> tool
  (Nothing, Nothing) -> kind

inspectingKinds :: [Text]
inspectingKinds = ["webSearch", "imageView", "contextCompaction", "plan"]

toolEffect :: Text -> Value -> ToolActivity.Effect
toolEffect kind item
  | kind == "fileChange" =
      ToolActivity.Edits
        (mapMaybe (string . member "path") (items (member "changes" item)))
  | kind `elem` inspectingKinds = ToolActivity.Inspects
  | otherwise = ToolActivity.Unclear

toolEvent :: Bool -> Value -> TurnEvent
toolEvent completed params = case (string (member "type" item), string (member "id" item)) of
  (Just kind, Just key)
    | kind `elem` toolKinds ->
        Tool
          ToolActivity
            { id = key
            , name = Just (toolName kind item)
            , status = toolStatus completed item
            , effect = Just (toolEffect kind item)
            , subject = Nothing
            , command
            , output = ToolActivity.Whole <$> (command *> printed)
            , exit = command *> Json.int (member "exitCode" item)
            }
    where
      command
        | kind == shellKind = string (member "command" item)
        | otherwise = Nothing
  _ -> Unrelated
  where
    item = member "item" params
    printed
      | completed = find (not . Text.null) (string (member "aggregatedOutput" item))
      | otherwise = Nothing

outputPiece :: Value -> TurnEvent
outputPiece params = case (string (member "itemId" params), string (member "delta" params)) of
  (Just key, Just delta) ->
    Tool
      ToolActivity
        { id = key
        , name = Nothing
        , status = ToolActivity.Running
        , effect = Nothing
        , subject = Nothing
        , command = Nothing
        , output = Just (ToolActivity.Piece delta)
        , exit = Nothing
        }
  _ -> Unrelated

turnOutcome :: Text -> Value -> TurnEvent
turnOutcome expected params
  | not (equalsString expected (member "id" turn)) = Unrelated
  | equalsString "completed" (member "status" turn) = TurnCompleted
  | otherwise =
      TurnFailed (fromMaybe "failed or interrupted" (string (path ["error", "message"] turn)))
  where
    turn = member "turn" params

inScope :: Text -> Text -> Value -> Bool
inScope thread turn params =
  equalsString thread (member "threadId" params)
    && maybe True (== turn) (string (member "turnId" params))

turnEvent :: Text -> Text -> Call -> TurnEvent
turnEvent thread turn call
  | not (inScope thread turn params) = Unrelated
  | otherwise = case call.method of
      "item/agentMessage/delta" -> maybe Unrelated AgentText (string (member "delta" params))
      "item/started" -> toolEvent False params
      "item/completed" -> toolEvent True params
      "item/commandExecution/outputDelta" -> outputPiece params
      "turn/completed" -> turnOutcome turn params
      _ -> Unrelated
  where
    params = call.params

commandText :: Value -> Maybe Text
commandText = \case
  String command -> Just command
  parts@(Array _) -> Just (Text.unwords (mapMaybe string (items parts)))
  _ -> Nothing

userInputMethods :: [Text]
userInputMethods = ["item/tool/requestUserInput", "tool/requestUserInput"]

interactionOfRequest :: Call -> Either Error (Maybe Interaction.Request)
interactionOfRequest call = case call.method of
  "item/commandExecution/requestApproval" ->
    Right
      (Just Interaction.CommandApproval {command = commandText (member "command" params), reason})
  "item/fileChange/requestApproval" -> Right (Just Interaction.FileChangeApproval {reason})
  method
    | method `elem` userInputMethods ->
        Just . Interaction.Questions
          <$> QuestionCodec.decode QuestionCodec.IdField (member "questions" params)
  _ -> Right Nothing
  where
    params = call.params
    reason = string (member "reason" params)

approvalDecision :: Interaction.Response -> Text
approvalDecision = \case
  Interaction.Allow -> "accept"
  Interaction.Cancelled -> "cancel"
  Interaction.Deny -> "decline"
  Interaction.Answers _ -> "decline"

answersJson :: Interaction.Response -> Value
answersJson = \case
  Interaction.Answers answers ->
    object
      [ (Key.fromText key, object [("answers", Json.array (map String values))])
      | (key, values) <- answers
      ]
  _ -> object []

serverResponse :: Call -> Interaction.Response -> Value
serverResponse call response
  | call.method `elem` userInputMethods = object [("answers", answersJson response)]
  | otherwise = object [("decision", String (approvalDecision response))]
