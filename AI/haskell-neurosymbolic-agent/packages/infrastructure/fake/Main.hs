module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Monad (unless, void, when)
import Data.Aeson (Value (Bool, Null, Object, String), object)
import Data.Aeson qualified as Aeson
import Data.Aeson.Key (Key)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as LazyByteString
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import System.Directory (doesFileExist, getCurrentDirectory, removeFile)
import System.Environment (getArgs, getEnv, lookupEnv)
import System.Exit (ExitCode (ExitFailure), exitSuccess, exitWith)
import System.FilePath ((</>))
import System.IO (SeekMode (AbsoluteSeek), hFlush, hPutStrLn, isEOF, stderr, stdout)
import System.Posix.IO
  ( LockRequest (WriteLock)
  , OpenFileFlags (creat)
  , OpenMode (ReadWrite)
  , defaultFileFlags
  , openFd
  , waitToSetLock
  )
import System.Process (getPid, spawnProcess)

emit :: Value -> IO ()
emit json = do
  Char8.putStrLn (LazyByteString.toStrict (Aeson.encode json))
  hFlush stdout

say :: String -> IO ()
say text = putStrLn text >> hFlush stdout

readMessage :: IO (Maybe Value)
readMessage = isEOF >>= receive
  where
    receive finished
      | finished = pure Nothing
      | otherwise = do
          line <- Char8.getLine
          either (fail . ("invalid message: " <>)) (pure . Just) (Aeson.eitherDecodeStrict line)

member :: Text -> Value -> Value
member name = \case
  Object fields -> fromMaybe Null (KeyMap.lookup (Key.fromText name) fields)
  _ -> Null

path :: [Text] -> Value -> Value
path names json = foldl (flip member) json names

number :: Int -> Value
number = Aeson.toJSON

list :: [Value] -> Value
list = Aeson.toJSON

optionalVariable :: String -> IO Value
optionalVariable name = maybe Null (String . Text.pack) <$> lookupEnv name

sleepForever :: IO ()
sleepForever = threadDelay 60000000

echoEnvironment :: IO ()
echoEnvironment = do
  cwd <- getCurrentDirectory
  config <- optionalVariable "CLAUDE_CONFIG_DIR"
  apiKey <- optionalVariable "ANTHROPIC_API_KEY"
  searchPath <- optionalVariable "PATH"
  emit $
    object
      [ ("cwd", String (Text.pack cwd))
      , ("config", config)
      , ("api_key", apiKey)
      , ("path", searchPath)
      ]

respond :: Value -> Value -> IO ()
respond identifier result = emit (object [("id", identifier), ("result", result)])

replyField :: [Text] -> IO Value
replyField names = maybe Null (path names) <$> readMessage

ask :: Value -> IO ()
ask identifier = do
  emit $
    object
      [ ("id", "approval-1")
      , ("method", "item/commandExecution/requestApproval")
      , ("params", object [("command", "ls")])
      ]
  decision <- replyField ["result"]
  emit (object [("method", "decision"), ("params", decision)])
  respond identifier (object [("ok", Bool True)])

rpcError :: Value -> Int -> Text -> Value
rpcError identifier code message =
  object
    [ ("id", identifier)
    , ("error", object [("code", number code), ("message", String message)])
    ]

handleRequest :: Value -> Text -> IO ()
handleRequest identifier = \case
  "initialize" -> respond identifier (object [("userAgent", "fake")])
  "account/read" -> do
    emit (object [("method", "noise"), ("params", object [])])
    respond identifier (object [("account", Null)])
  "ask" -> ask identifier
  _ -> emit (rpcError identifier (-32000) "boom")

serve :: (Value -> Text -> Value -> IO ()) -> IO ()
serve handler = do
  message <- readMessage
  case message of
    Nothing -> pure ()
    Just received -> do
      case (member "id" received, member "method" received) of
        (Null, _) -> pure ()
        (identifier, String method) -> handler identifier method (member "params" received)
        _ -> pure ()
      serve handler

rpc :: IO ()
rpc = do
  hPutStrLn stderr "warming up"
  serve (\identifier method _ -> handleRequest identifier method)

holdLock :: FilePath -> IO ()
holdLock target = do
  descriptor <- openFd target ReadWrite defaultFileFlags {creat = Just 0o600}
  waitToSetLock descriptor (WriteLock, AbsoluteSeek, 0, 0)
  say "locked"
  sleepForever

spawnSleep :: String -> IO Int
spawnSleep seconds = do
  child <- spawnProcess "/bin/sleep" [seconds]
  maybe 0 fromIntegral <$> getPid child

spawnGrandchild :: IO ()
spawnGrandchild = do
  child <- spawnSleep "60"
  emit (object [("grandchild", number child)])
  sleepForever

hang :: IO ()
hang = do
  emit (object [("ready", Bool True)])
  sleepForever

scenario :: IO String
scenario = fromMaybe "normal" <$> lookupEnv "FAKE_SCENARIO"

markerIn :: FilePath -> FilePath
markerIn home = home </> "logged-in"

marker :: String -> IO FilePath
marker variable = markerIn <$> getEnv variable

signedIn :: String -> IO Bool
signedIn variable = marker variable >>= doesFileExist

signIn :: String -> IO ()
signIn variable = marker variable >>= (`writeFile` "")

signOut :: String -> IO ()
signOut variable = do
  present <- signedIn variable
  when present (marker variable >>= removeFile)

claudeStatus :: IO ()
claudeStatus = signedIn "CLAUDE_CONFIG_DIR" >>= answer
  where
    answer present
      | present = do
          emit $
            object
              [ ("loggedIn", Bool True)
              , ("email", "me@example.com")
              , ("authMethod", "claude.ai")
              ]
          exitSuccess
      | otherwise = do
          emit (object [("loggedIn", Bool False)])
          exitWith (ExitFailure 1)

claudeUrl :: String
claudeUrl = "https://claude.com/cai/oauth/authorize?state=fixture"

claudeLogin :: IO ()
claudeLogin = do
  hPutStrLn stderr "Opening browser to sign in..."
  say ("If browser did not open: \ESC]8;;" <> claudeUrl <> "\ESC\\" <> claudeUrl)
  hPutStrLn stderr claudeUrl
  current <- scenario
  when (current == "login-fails") (exitWith (ExitFailure 1))
  signIn "CLAUDE_CONFIG_DIR"
  say "Login successful."

claudeLogout :: IO ()
claudeLogout = do
  signOut "CLAUDE_CONFIG_DIR"
  say "Successfully logged out"

codexAccount :: IO Value
codexAccount = described <$> signedIn "CODEX_HOME"
  where
    described present
      | present = object [("type", "chatgpt"), ("email", "me@example.com")]
      | otherwise = Null

loginCompleted :: Text -> Bool -> IO ()
loginCompleted loginId success =
  emit $
    object
      [ ("method", "account/login/completed")
      , ("params", object [("loginId", String loginId), ("success", Bool success)])
      ]

codexLogin :: Value -> Value -> IO ()
codexLogin identifier params = do
  respond identifier (object (("loginId", "login-1") : link))
  loginCompleted "other-login" True
  approved <- (/= "login-rejected") <$> scenario
  when approved (signIn "CODEX_HOME")
  loginCompleted "login-1" approved
  where
    link
      | member "type" params == String "chatgptDeviceCode" =
          [ ("verificationUrl", "https://auth.openai.com/codex/device")
          , ("userCode", "ABCD")
          ]
      | otherwise = [("authUrl", "https://auth.openai.com/authorize?state=fixture")]

modelPage :: Value -> Value -> IO ()
modelPage identifier params = do
  current <- scenario
  let first = member "cursor" params == Null || current == "repeat-cursor"
  let page
        | first = [("data", list [model "first"]), ("nextCursor", "page2")]
        | otherwise = [("data", list [model "second"]), ("nextCursor", Null)]
  respond identifier (object page)
  where
    model name = object [("id", String name), ("displayName", String (Text.toTitle name))]

recordIn :: FilePath -> FilePath -> Value -> IO ()
recordIn home name = Aeson.encodeFile (home </> name)

record :: String -> FilePath -> Value -> IO ()
record variable name json = getEnv variable >>= \home -> recordIn home name json

drainInput :: IO ()
drainInput = do
  finished <- isEOF
  unless finished (Char8.getLine >> drainInput)

textDelta :: Text -> IO ()
textDelta text =
  emit $
    object
      [ ("type", "stream_event")
      , ("event", object [("delta", object [("type", "text_delta"), ("text", String text)])])
      ]

claudeResult :: Bool -> Text -> IO ()
claudeResult success result =
  emit $
    object
      [ ("type", "result")
      , ("subtype", subtype)
      , ("is_error", Bool (not success))
      , ("result", String result)
      , ("session_id", "claude-session")
      ]
  where
    subtype
      | success = "success"
      | otherwise = "error_max_turns"

claudePermission :: IO Bool
claudePermission = do
  emit $
    object
      [ ("type", "control_request")
      , ("request_id", "permission")
      ,
        ( "request"
        , object
            [ ("subtype", "can_use_tool")
            , ("tool_name", "Bash")
            , ("input", object [("command", "ls")])
            ]
        )
      ]
  behavior <- replyField ["response", "response", "behavior"]
  record "CLAUDE_CONFIG_DIR" "permission" behavior
  pure (behavior == String "allow")

claudeToolEvents :: Bool -> IO ()
claudeToolEvents allowed = do
  emit $
    object
      [ ("type", "stream_event")
      , ("event", object [("type", "content_block_start"), ("content_block", toolUse)])
      ]
  emit (object [("type", "assistant"), ("message", object [("content", list [toolUse])])])
  emit $
    object
      [ ("type", "user")
      ,
        ( "message"
        , object
            [
              ( "content"
              , list
                  [ object
                      [ ("type", "tool_result")
                      , ("tool_use_id", "tool-1")
                      , ("is_error", Bool (not allowed))
                      ]
                  ]
              )
            ]
        )
      ]
  where
    toolUse = object [("type", "tool_use"), ("id", "tool-1"), ("name", "Bash")]

claudeTurn :: [String] -> IO ()
claudeTurn arguments = do
  record "CLAUDE_CONFIG_DIR" "arguments" (list (map (String . Text.pack) arguments))
  void readMessage
  emit (object [("type", "system"), ("subtype", "init"), ("session_id", "claude-session")])
  emit $
    object
      [ ("type", "control_response")
      , ("response", object [("subtype", "success"), ("request_id", "initialize")])
      ]
  user <- replyField ["message", "content"]
  record "CLAUDE_CONFIG_DIR" "user" user
  current <- scenario
  case current of
    "hang-turn" -> do
      textDelta "partial"
      void (spawnSleep "61")
      sleepForever
    "failed" -> claudeResult False "max turns"
    "unstreamed" -> claudeResult True "Plain answer"
    "prove" -> do
      let asked = case user of
            String text -> text
            _ -> Text.empty
          reply
            | "Formalize" `Text.isPrefixOf` asked = "```lean\n∀ a b : Nat, a + b = b + a\n```"
            | "rejected" `Text.isInfixOf` asked = "```lean\nintro a b\nomega\n```"
            | otherwise = "```lean\nintro a b\nrfl\n```"
      textDelta reply
      claudeResult True reply
    "claims" -> do
      let reply =
            "Yes, it is.\n\n```claim\n∀ a b : Nat, a + b = b + a\n:= by\nintro a b\nomega\n```\n\n```claim\n∀ n : Nat, n = 0\n:= by\nintro n\nomega\n```\n"
      textDelta reply
      claudeResult True reply
    "model" -> do
      let asked = case user of
            String text -> text
            _ -> Text.empty
          reply
            | "Formalize" `Text.isPrefixOf` asked =
                "```definitions\ndef double (n : Nat) : Nat := n + n\n```\n```lean\n∀ n : Nat, double n = 2 * n\n```"
            | otherwise = "```lean\nintro n\nunfold double\nomega\n```"
      textDelta reply
      claudeResult True reply
    "property" -> do
      let reply = "Here is the test.\n\n```property\necho \"tried 1000 inputs\"\n```\n"
      textDelta reply
      claudeResult True reply
    "property-counter" -> do
      let reply =
            "```property\necho checking\necho \"COUNTEREXAMPLE: values=[] raised ZeroDivisionError\"\nexit 1\n```\n"
      textDelta reply
      claudeResult True reply
    "refute" -> do
      let asked = case user of
            String text -> text
            _ -> Text.empty
          reply
            | "Formalize" `Text.isPrefixOf` asked = "```lean\n∀ n : Nat, ∃ k : Nat, n = 2 * k\n```"
            | otherwise = "```refutation\nintro h\nhave ⟨k, hk⟩ := h 1\nomega\n```"
      textDelta reply
      claudeResult True reply
    _ -> do
      claudePermission >>= claudeToolEvents
      textDelta "Hello "
      textDelta "세계"
      claudeResult True "Hello 세계"
  drainInput

notification :: Text -> [(Key, Value)] -> IO ()
notification method params = emit (object [("method", String method), ("params", object params)])

scoped :: Text -> [(Key, Value)] -> [(Key, Value)]
scoped thread extra = ("threadId", String thread) : ("turnId", "turn1") : extra

commandItem :: Text -> Value
commandItem status =
  object
    [ ("type", "commandExecution")
    , ("id", "cmd-1")
    , ("command", "ls")
    , ("status", String status)
    ]

codexApproval :: IO Bool
codexApproval = do
  emit $
    object
      [ ("id", "approval-1")
      , ("method", "item/commandExecution/requestApproval")
      , ("params", object (scoped "codex-session" [("command", "ls"), ("reason", "list files")]))
      ]
  decision <- replyField ["result", "decision"]
  record "CODEX_HOME" "decision" decision
  pure (decision == String "accept")

codexTurn :: Value -> IO ()
codexTurn identifier = do
  notification
    "turn/started"
    [("threadId", "codex-session"), ("turn", object [("id", "turn1")])]
  respond identifier (object [("turn", object [("id", "turn1")])])
  notification "item/agentMessage/delta" (scoped "other" [("delta", "wrong")])
  notification "item/started" (scoped "codex-session" [("item", commandItem "inProgress")])
  accepted <- codexApproval
  let verdict
        | accepted = "completed"
        | otherwise = "declined"
  notification
    "item/completed"
    (scoped "codex-session" [("item", commandItem verdict)])
  notification "item/agentMessage/delta" (scoped "codex-session" [("delta", "Hello ")])
  notification "item/agentMessage/delta" (scoped "codex-session" [("delta", "세계")])
  current <- scenario
  let turn
        | current == "turn-failed" =
            [ ("id", "turn1")
            , ("status", "failed")
            , ("error", object [("message", "fixture failure")])
            ]
        | otherwise = [("id", "turn1"), ("status", "completed")]
  notification "turn/completed" [("threadId", "codex-session"), ("turn", object turn)]

codexThread :: Value -> Text -> Value -> IO ()
codexThread identifier method params = do
  record "CODEX_HOME" "thread" (object [("method", String method), ("params", params)])
  notification
    "item/agentMessage/delta"
    [("threadId", "codex-session"), ("turnId", "turn1"), ("delta", "stale")]
  respond identifier (object [("thread", object [("id", "codex-session")])])

handleAppServer :: Value -> Text -> Value -> IO ()
handleAppServer identifier method params = case method of
  "thread/start" -> codexThread identifier method params
  "thread/resume" -> codexThread identifier method params
  "turn/start" -> codexTurn identifier
  "initialize" -> respond identifier (object [("userAgent", "fake")])
  "account/read" -> codexAccount >>= \account -> respond identifier (object [("account", account)])
  "account/login/start" -> codexLogin identifier params
  "account/logout" -> signOut "CODEX_HOME" >> respond identifier (object [])
  "model/list" -> modelPage identifier params
  _ -> respond identifier Null

acpEmit :: [(Key, Value)] -> IO ()
acpEmit fields = emit (object (("jsonrpc", "2.0") : fields))

acpRespond :: Value -> Value -> IO ()
acpRespond identifier result = acpEmit [("id", identifier), ("result", result)]

acpFail :: Value -> Int -> Text -> IO ()
acpFail identifier code message =
  acpEmit
    [ ("id", identifier)
    , ("error", object [("code", number code), ("message", String message)])
    ]

acpUpdate :: Text -> [(Key, Value)] -> IO ()
acpUpdate session change =
  acpEmit
    [ ("method", "session/update")
    , ("params", object [("sessionId", String session), ("update", object change)])
    ]

acpChunk :: Text -> Text -> IO ()
acpChunk session text =
  acpUpdate
    session
    [ ("sessionUpdate", "agent_message_chunk")
    , ("content", object [("type", "text"), ("text", String text)])
    ]

acpTool :: Text -> Text -> [(Key, Value)]
acpTool kind status =
  [ ("sessionUpdate", String kind)
  , ("toolCallId", "call-1")
  , ("name", "run_command")
  , ("kind", "execute")
  , ("title", "ls")
  , ("status", String status)
  ]

acpPermission :: FilePath -> IO Bool
acpPermission home = do
  acpEmit
    [ ("id", "1")
    , ("method", "session/request_permission")
    ,
      ( "params"
      , object
          [ ("sessionId", "agy-session")
          , ("toolCall", object (acpTool "tool_call" "pending"))
          ,
            ( "options"
            , list
                [ object [("optionId", "allow"), ("kind", "allow_once")]
                , object [("optionId", "deny"), ("kind", "reject_once")]
                ]
            )
          ]
      )
    ]
  reply <- fromMaybe Null <$> readMessage
  let option = path ["result", "outcome", "optionId"] reply
  recordIn home "outcome" (object [("jsonrpc", member "jsonrpc" reply), ("option", option)])
  pure (option == String "allow")

acpPrompt :: FilePath -> Value -> Value -> IO ()
acpPrompt home identifier params = do
  recordIn home "prompt" params
  acpChunk "other" "wrong"
  acpUpdate "agy-session" (acpTool "tool_call" "in_progress")
  allowed <- acpPermission home
  let verdict
        | allowed = "completed"
        | otherwise = "failed"
  acpUpdate "agy-session" (acpTool "tool_call_update" verdict)
  acpChunk "agy-session" "Hello "
  acpChunk "agy-session" "세계"
  current <- scenario
  let stopReason
        | current == "turn-failed" = "refusal"
        | otherwise = "end_turn"
  acpRespond identifier (object [("stopReason", stopReason)])

acpSession :: FilePath -> Value -> Text -> Value -> IO ()
acpSession home identifier method params = do
  recordIn home "session" (object [("method", String method), ("params", params)])
  acpChunk "agy-session" "history"
  acpRespond identifier $
    object
      [ ("sessionId", "agy-session")
      ,
        ( "models"
        , object
            [
              ( "availableModels"
              , list [object [("modelId", "gemini-test"), ("name", "Gemini Test")]]
              )
            ]
        )
      ]

acpInitialize :: Value -> IO ()
acpInitialize identifier = do
  current <- scenario
  let version
        | current == "old-protocol" = 0
        | otherwise = 1
  acpRespond identifier $
    object
      [ ("protocolVersion", number version)
      , ("authMethods", list [object [("id", "oauth-personal")]])
      ]

acpAuthenticate :: FilePath -> Value -> IO ()
acpAuthenticate home identifier = scenario >>= decide
  where
    decide current
      | current == "login-rejected" = acpFail identifier (-32000) "Authentication required"
      | otherwise = writeFile (markerIn home) "" >> acpRespond identifier (object [])

handleAcp :: FilePath -> Value -> Text -> Value -> IO ()
handleAcp home identifier method params = do
  present <- doesFileExist (markerIn home)
  case method of
    "initialize" -> acpInitialize identifier
    "authenticate" -> acpAuthenticate home identifier
    "logout" -> do
      when present (removeFile (markerIn home))
      acpRespond identifier (object [])
    _ | not present -> acpFail identifier (-32000) "Authentication required"
    "session/list" -> acpRespond identifier (object [("sessions", list [])])
    "session/new" -> acpSession home identifier method params
    "session/resume" -> acpSession home identifier method params
    "session/set_model" -> recordIn home "model" params >> acpRespond identifier (object [])
    "session/set_mode" -> recordIn home "mode" params >> acpRespond identifier (object [])
    "session/close" -> recordIn home "closed" params >> acpRespond identifier (object [])
    "session/prompt" -> acpPrompt home identifier params
    _ -> acpFail identifier (-32601) "Method not found"

acp :: FilePath -> IO ()
acp home = do
  message <- readMessage
  case message of
    Nothing -> pure ()
    Just received -> do
      case (member "jsonrpc" received, member "id" received, member "method" received) of
        (String "2.0", identifier, String method)
          | identifier /= Null -> handleAcp home identifier method (member "params" received)
        (_, identifier, _)
          | identifier /= Null -> acpFail identifier (-32600) "Invalid request"
        _ -> pure ()
      acp home

leanMessage :: Text -> Int -> Int -> Text -> IO ()
leanMessage severity line column text =
  emit $
    object
      [ ("severity", String severity)
      , ("data", String text)
      , ("pos", object [("line", number line), ("column", number column)])
      ]

lean :: IO ()
lean = do
  source <- Char8.getContents
  let rows = Char8.lines source
      mentions word = word `Char8.isInfixOf` source
      axiomsLine = length (takeWhile (not . Char8.isPrefixOf "#print axioms") rows) + 1
      asksAxioms = axiomsLine <= length rows
      announce names =
        when asksAxioms $
          leanMessage "information" axiomsLine 0 ("'claim' depends on axioms: [" <> names <> "]")
      answer
        | mentions "fake_hang" = sleepForever
        | mentions "fake_garbage" = say "not json"
        | mentions "fake_crash" = exitWith (ExitFailure 3)
        | mentions "fake_environment" = do
            secret <- lookupEnv "ANTHROPIC_API_KEY"
            home <- lookupEnv "HOME"
            leanMessage
              "warning"
              1
              0
              ( Text.pack
                  ("secret=" <> fromMaybe "none" secret <> " home=" <> maybe "none" (const "set") home)
              )
            announce "propext"
        | mentions "fake_path" = do
            found <- lookupEnv "LEAN_PATH"
            leanMessage
              "warning"
              1
              0
              ( Text.pack
                  ( "path="
                      <> fromMaybe "none" found
                      <> " first="
                      <> maybe "" Char8.unpack (listToMaybe rows)
                  )
              )
            announce "propext"
        | mentions "MissingModule" = do
            leanMessage "error" 1 0 "unknown module prefix 'MissingModule'\n\nNo directory"
            exitWith (ExitFailure 1)
        | mentions "fake_error" = do
            leanMessage "error" (axiomsLine - 1) 2 "fake failure"
            announce "sorryAx"
            exitWith (ExitFailure 1)
        | otherwise = do
            unless asksAxioms (leanMessage "information" 1 0 "True : Prop")
            announce "propext"
  answer

main :: IO ()
main = do
  arguments <- getArgs
  case arguments of
    ["acp", "--gemini-dir", home] -> acp home
    "-p" : _ -> claudeTurn arguments
    ["auth", "status", "--json"] -> claudeStatus
    ["auth", "login"] -> claudeLogin
    ["auth", "logout"] -> claudeLogout
    ["app-server", "--listen", "stdio://"] -> serve handleAppServer
    ["echo-environment"] -> echoEnvironment
    ["rpc"] -> rpc
    ["invalid-json"] -> say "not json"
    ["long-line"] -> say (replicate 2000 'x')
    ["exit", code] -> case reads code of
      [(0, "")] -> exitSuccess
      [(status, "")] -> exitWith (ExitFailure status)
      _ -> exitWith (ExitFailure 64)
    ["hang"] -> hang
    ["--print-prefix"] -> say "/nonexistent-lean-prefix"
    ["--version"] -> say "Lean (fake)"
    "--json" : "--stdin" : _ -> lean
    ["spawn-grandchild"] -> spawnGrandchild
    ["hold-lock", target] -> holdLock target
    _ -> exitWith (ExitFailure 64)
