module ClaudeProtocolTest (tests) where

import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (String))
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Fixture qualified
import GHC.Stack (HasCallStack)
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity (..))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.ClaudeProtocol qualified as Claude
import Protocol.JsonAccess qualified as Json
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

display :: Claude.Message -> Text
display = \case
  Claude.Initialized -> "initialized"
  Claude.SessionStarted session -> "session " <> session
  Claude.TextDelta text -> "text " <> text
  Claude.ToolActivities tools -> "tools " <> Text.intercalate "," (map Fixture.showTool tools)
  Claude.PermissionRequest {interaction} -> "permission " <> Fixture.showInteraction interaction
  Claude.UnsupportedControlRequest requestId -> "unsupported " <> Json.render requestId
  Claude.Completed {sessionId, result} ->
    "completed " <> sessionId <> " " <> fromMaybe "-" result
  Claude.Failed reason -> "failed " <> reason
  Claude.Ignored -> "ignored"

decode :: Text -> Text
decode = display . Fixture.ok . Claude.decode . Fixture.parse

bashRequest :: Value
bashRequest =
  Fixture.parse
    "{'type':'control_request','request_id':'permission','request':{'subtype':'can_use_tool','tool_name':'Bash','tool_use_id':'tool-1','input':{'command':'ls'}}}"

questionRequest :: Value
questionRequest =
  Fixture.parse
    "{'type':'control_request','request_id':'question','request':{'subtype':'can_use_tool','tool_name':'AskUserQuestion','input':{'questions':[{'question':'Choose?','options':[{'label':'A'},{'label':'B'}],'multiSelect':false}]}}}"

permissionParts :: (HasCallStack) => Value -> (Value, Value, Interaction.Request)
permissionParts json = case Fixture.ok (Claude.decode json) of
  Claude.PermissionRequest {requestId, input, interaction} -> (requestId, input, interaction)
  other -> error ("expected a permission request, got " <> Text.unpack (display other))

respond :: Value -> Interaction.Response -> Value
respond json = Claude.permissionResponse requestId input interaction
  where
    (requestId, input, interaction) = permissionParts json

interactionOf :: Value -> Interaction.Request
interactionOf json = interaction
  where
    (_, _, interaction) = permissionParts json

denyJson :: Text -> Value
denyJson requestId =
  Fixture.parse
    ( "{'type':'control_response','response':{'subtype':'success','request_id':'"
        <> requestId
        <> "','response':{'behavior':'deny','message':'User declined or cancelled the request'}}}"
    )

prompt :: Maybe Text -> Maybe Text -> ClaudePermissionMode -> Prompt
prompt sessionId model mode =
  Prompt
    { text = "hello"
    , sessionId
    , options = Prompt.defaultOptions {Prompt.model = model, Prompt.claudePermissionMode = mode}
    }

commonArguments :: [Text]
commonArguments =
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
  , Fixture.quoted "{'disableAllHooks':true}"
  , "--setting-sources"
  , "user"
  , "--strict-mcp-config"
  , "--mcp-config"
  , "/profile/mcp.json"
  , "--permission-mode"
  ]

showStatus :: Either Error AuthStatus -> Text
showStatus = \case
  Right status ->
    Text.unwords
      [ flag status.authenticated
      , fromMaybe "-" status.account
      , fromMaybe "-" status.authMethod
      ]
  Left failure -> Error.toMessage failure
  where
    flag authenticated
      | authenticated = "true"
      | otherwise = "false"

tests :: [TestTree]
tests =
  [ testCase "recorded turn decodes in order" $ do
      recorded <- Fixture.messages "claude-turn.jsonl"
      assertEqual
        "turn"
        [ "initialized"
        , "session claude-session"
        , "tools tool-1:Bash:pending:unclear"
        , "tools tool-1:Bash:running:unclear"
        , "tools tool-1:-:completed:-"
        , "text Hello "
        , "text 세계"
        , "completed claude-session Hello 세계"
        ]
        (map (display . Fixture.ok . Claude.decode) recorded)
  , testCase "failed result reports reason" $
      assertEqual
        "failed"
        "failed max turns"
        ( decode
            "{'type':'result','subtype':'error_max_turns','is_error':true,'result':'max turns','session_id':'s'}"
        )
  , testCase "failed initialization is an error" $
      Fixture.checkError
        "init"
        (Error.TurnFailed "Claude initialization failed")
        ( Claude.decode $
            Fixture.parse
              "{'type':'control_response','response':{'subtype':'error','request_id':'initialize'}}"
        )
  , testCase "session without id is a violation" $
      Fixture.checkError
        "init"
        (Error.ProtocolViolation "runtime response is missing /session_id")
        (Claude.decode (Fixture.parse "{'type':'system','subtype':'init'}"))
  , testCase "tool permission is decoded" $
      assertEqual
        "interaction"
        (Fixture.quoted "tool Bash {'command':'ls'}")
        (Fixture.showInteraction (interactionOf bashRequest))
  , testCase "allowed tool keeps input" $
      assertEqual
        "allow"
        ( Fixture.parse
            "{'type':'control_response','response':{'subtype':'success','request_id':'permission','response':{'behavior':'allow','updatedInput':{'command':'ls'}}}}"
        )
        (respond bashRequest Interaction.Allow)
  , testCase "refused tool is denied" $
      for_ [Interaction.Deny, Interaction.Cancelled, Interaction.Answers [("x", ["y"])]] $
        \response -> assertEqual "deny" (denyJson "permission") (respond bashRequest response)
  , testCase "questions are decoded" $
      assertEqual
        "questions"
        "questions Choose??[A|B]"
        (Fixture.showInteraction (interactionOf questionRequest))
  , testCase "answers are joined into input" $
      assertEqual
        "answers"
        ( Fixture.parse
            "{'type':'control_response','response':{'subtype':'success','request_id':'question','response':{'behavior':'allow','updatedInput':{'answers':{'Choose?':'A, B'},'questions':[{'question':'Choose?','options':[{'label':'A'},{'label':'B'}],'multiSelect':false}]}}}}"
        )
        (respond questionRequest (Interaction.Answers [("Choose?", ["A", "B"])]))
  , testCase "unanswered questions are denied" $
      assertEqual "deny" (denyJson "question") (respond questionRequest Interaction.Allow)
  , testCase "unsupported control requests get errors" $ do
      assertEqual
        "decoded"
        (Fixture.quoted "unsupported 'r1'")
        ( decode
            "{'type':'control_request','request_id':'r1','request':{'subtype':'hook_callback'}}"
        )
      assertEqual
        "response"
        ( Fixture.parse
            "{'type':'control_response','response':{'subtype':'error','request_id':'r1','error':'Unsupported control request'}}"
        )
        (Claude.unsupportedControlResponse (String "r1"))
  , testCase "turn arguments follow prompt" $ do
      assertEqual
        "new turn"
        (commonArguments <> ["default"])
        ( Claude.turnArguments
            "/profile/mcp.json"
            (prompt Nothing Nothing ClaudePermissionMode.Default)
        )
      assertEqual
        "resumed bypass turn"
        ( commonArguments
            <> [ "bypassPermissions"
               , "--allow-dangerously-skip-permissions"
               , "--model"
               , "opus"
               , "--resume"
               , "s1"
               ]
        )
        ( Claude.turnArguments
            "/profile/mcp.json"
            (prompt (Just "s1") (Just "opus") ClaudePermissionMode.BypassPermissions)
        )
  , testCase "system prompt is appended as a single argument" $ do
      let configured =
            (prompt Nothing Nothing ClaudePermissionMode.Default)
              { Prompt.options =
                  Prompt.defaultOptions {Prompt.systemPrompt = Just "- Answer in Korean.\n- Be brief."}
              }
      assertEqual
        "with system prompt"
        (commonArguments <> ["default", "--append-system-prompt=- Answer in Korean.\n- Be brief."])
        (Claude.turnArguments "/profile/mcp.json" configured)
  , testCase "auth status is parsed" $ do
      assertEqual
        "signed in"
        "true me@example.com claude.ai"
        ( showStatus $
            Claude.parseAuthStatus
              (Fixture.line "{'loggedIn':true,'email':'me@example.com','authMethod':'claude.ai'}")
              0
        )
      assertEqual
        "signed out"
        "false - -"
        (showStatus (Claude.parseAuthStatus (Fixture.line "{'loggedIn':false}\n") 1))
  , testCase "auth status rejects inconsistent output" $ do
      Fixture.checkError
        "exit"
        (Error.ProcessFailed 1)
        (Claude.parseAuthStatus (Fixture.line "{'loggedIn':true}") 1)
      Fixture.checkError
        "json"
        (Error.ProtocolViolation "Claude auth status did not return valid JSON")
        (Claude.parseAuthStatus "Not logged in" 1)
      Fixture.checkError
        "field"
        (Error.ProtocolViolation "Claude auth status has no loggedIn field")
        (Claude.parseAuthStatus "{}" 0)
  , testCase "tools are classified by what they do to files" $
      assertEqual
        "effects"
        [ "tools e:Edit:pending:edits[]"
        , "tools e:Edit:running:edits[src/A.hs],n:NotebookEdit:running:edits[n.ipynb]"
        , "tools r:Read:running:inspects,b:Bash:running:unclear,m:mcp__x__y:running:unclear"
        ]
        [ decode
            "{'type':'stream_event','event':{'type':'content_block_start','content_block':{'type':'tool_use','id':'e','name':'Edit','input':{}}}}"
        , decode
            "{'type':'assistant','message':{'content':[{'type':'tool_use','id':'e','name':'Edit','input':{'file_path':'src/A.hs'}},{'type':'tool_use','id':'n','name':'NotebookEdit','input':{'notebook_path':'n.ipynb'}}]}}"
        , decode
            "{'type':'assistant','message':{'content':[{'type':'tool_use','id':'r','name':'Read','input':{'file_path':'src/A.hs'}},{'type':'tool_use','id':'b','name':'Bash','input':{'command':'ls'}},{'type':'tool_use','id':'m','name':'mcp__x__y','input':{}}]}}"
        ]
  , testCase "a tool reports what it acts on" $
      assertEqual
        "subjects"
        [Just "cabal test", Just "src/A.hs", Just "TODO", Nothing, Nothing :: Maybe Text]
        ( case Claude.decode
            ( Fixture.parse
                "{'type':'assistant','message':{'content':[{'type':'tool_use','id':'b','name':'Bash','input':{'command':'cabal test','description':'run the tests'}},{'type':'tool_use','id':'r','name':'Read','input':{'file_path':'src/A.hs'}},{'type':'tool_use','id':'g','name':'Grep','input':{'pattern':'TODO','path':'src'}},{'type':'tool_use','id':'e','name':'Edit','input':{}},{'type':'tool_result','tool_use_id':'b'}]}}"
            ) of
            Right (Claude.ToolActivities tools) -> [tool.subject | tool <- tools]
            _ -> []
        )
  , testCase "a shell command and what it printed are kept apart from other tools" $ do
      let decoded source = case Claude.decode (Fixture.parse source) of
            Right (Claude.ToolActivities tools) -> [(tool.command, tool.output) | tool <- tools]
            _ -> []
      assertEqual
        "commands"
        [(Just "cabal test", Nothing), (Nothing :: Maybe Text, Nothing)]
        ( decoded
            "{'type':'assistant','message':{'content':[{'type':'tool_use','id':'b','name':'Bash','input':{'command':'cabal test'}},{'type':'tool_use','id':'r','name':'Read','input':{'file_path':'src/A.hs'}}]}}"
        )
      assertEqual
        "outputs"
        [ (Nothing, Just (ToolActivity.Whole "ok"))
        , (Nothing, Just (ToolActivity.Whole "one\ntwo"))
        , (Nothing :: Maybe Text, Nothing)
        ]
        ( decoded
            "{'type':'user','message':{'content':[{'type':'tool_result','tool_use_id':'b','content':'ok'},{'type':'tool_result','tool_use_id':'c','content':[{'type':'text','text':'one'},{'type':'image'},{'type':'text','text':'two'}]},{'type':'tool_result','tool_use_id':'d'}]}}"
        )
  ]
