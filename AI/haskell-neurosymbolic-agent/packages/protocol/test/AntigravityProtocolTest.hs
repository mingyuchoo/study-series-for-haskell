module AntigravityProtocolTest (tests) where

import Chat.Interaction qualified as Interaction
import Data.Aeson (object)
import Data.Either (isLeft, isRight)
import Data.Text (Text)
import Fixture qualified
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (..))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.AntigravityProtocol qualified as Acp
import Protocol.CodexProtocol qualified as Codex
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

call :: Text -> Text -> Acp.Call
call method text = Codex.Call {method, params = Fixture.parse text}

failure :: Int -> Codex.RpcError
failure code = Codex.RpcError {code, message = "boom"}

permission :: Acp.Call
permission =
  call
    "session/request_permission"
    "{'sessionId':'s','toolCall':{'toolCallId':'c','name':'run_command','kind':'execute','title':'ls'},'options':[{'optionId':'allow','kind':'allow_once'},{'optionId':'deny','kind':'reject_once'}]}"

showUpdate :: Acp.Update -> Text
showUpdate = \case
  Acp.AgentText text -> "text " <> text
  Acp.Tool tool -> "tool " <> Fixture.showTool tool
  Acp.Unrelated -> "unrelated"

described :: Either Error ()
described = Left (Acp.describeError (failure (-32000)))

tests :: [TestTree]
tests =
  [ testCase "requests are encoded" $ do
      assertEqual "arguments" ["acp", "--gemini-dir", "/profile"] (Acp.acpArguments "/profile")
      assertEqual
        "envelope"
        (Fixture.parse "{'jsonrpc':'2.0','id':1}")
        (Acp.envelope (Fixture.parse "{'id':1}"))
      assertEqual
        "methods"
        ["session/new", "session/resume", "session/set_model", "session/prompt"]
        ( map
            (.method)
            [ Acp.sessionOpen "/work" Nothing
            , Acp.sessionOpen "/work" (Just "s")
            , Acp.setModel "s" "gemini"
            , Acp.prompt "s" "hello"
            ]
        )
      assertEqual
        "resume"
        (Fixture.parse "{'sessionId':'s','cwd':'/work','mcpServers':[]}")
        (Acp.sessionOpen "/work" (Just "s")).params
      assertEqual
        "prompt"
        (Fixture.parse "{'sessionId':'s','prompt':[{'type':'text','text':'hello'}]}")
        (Acp.prompt "s" "hello").params
  , testCase "initialization is checked" $ do
      assertBool "accepted" . isRight . Acp.initialized $
        Fixture.parse "{'protocolVersion':1,'authMethods':[{'id':'oauth-personal'}]}"
      Fixture.checkError
        "version"
        (Error.ProtocolViolation "Antigravity ACP protocol version 1 is required")
        (Acp.initialized (Fixture.parse "{'protocolVersion':2}"))
      Fixture.checkError
        "login"
        (Error.ProtocolViolation "runtime does not advertise Google login")
        ( Acp.initialized $
            Fixture.parse "{'protocolVersion':1,'authMethods':[{'id':'gemini-api-key'}]}"
        )
  , testCase "account status follows auth errors" $ do
      let authenticated result = (Fixture.ok (Acp.accountStatus result)).authenticated
      assertEqual "signed in" True (authenticated (Right (object [])))
      assertEqual "signed out" False (authenticated (Left (failure (-32000))))
      Fixture.checkError
        "other"
        (Error.ProtocolViolation "native RPC error -32603: boom")
        (Acp.accountStatus (Left (failure (-32603))))
      Fixture.checkError "described" (Error.SignedOut Provider.Antigravity) described
  , testCase "sessions and models are decoded" $ do
      let session =
            Fixture.parse
              "{'sessionId':'s','models':{'availableModels':[{'modelId':'a','name':'A'},{'modelId':'b'},{'name':'skipped'}]}}"
      assertEqual "id" "s" (Fixture.ok (Acp.sessionId Nothing session))
      assertEqual "resumed" "kept" (Fixture.ok (Acp.sessionId (Just "kept") (object [])))
      assertBool "missing" (isLeft (Acp.sessionId Nothing (object [])))
      assertEqual
        "models"
        [("a", "A"), ("b", "b")]
        [(model.id, model.name) | model <- Acp.models session]
  , testCase "updates are scoped to the session" $ do
      let update text = showUpdate (Acp.update "s" (call "session/update" text))
      assertEqual
        "updates"
        [ "text hi"
        , "unrelated"
        , "tool c:ls:pending:-"
        , "tool c:run_command:failed:-"
        , "unrelated"
        ]
        [ update
            "{'sessionId':'s','update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':'hi'}}}"
        , update
            "{'sessionId':'x','update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':'hi'}}}"
        , update
            "{'sessionId':'s','update':{'sessionUpdate':'tool_call','toolCallId':'c','name':'run_command','title':'ls','status':'pending'}}"
        , update
            "{'sessionId':'s','update':{'sessionUpdate':'tool_call_update','toolCallId':'c','name':'run_command','status':'failed'}}"
        , update "{'sessionId':'s','update':{'sessionUpdate':'usage_update'}}"
        ]
  , testCase "stop reasons decide the turn" $ do
      assertBool "end" (isRight (Acp.turnStopped (Fixture.parse "{'stopReason':'end_turn'}")))
      Fixture.checkError
        "refusal"
        (Error.TurnFailed "Antigravity turn stopped: refusal")
        (Acp.turnStopped (Fixture.parse "{'stopReason':'refusal'}"))
  , testCase "permissions become interactions" $ do
      assertEqual
        "interactions"
        ["command ls (-)", "tool edit_file notes.md", "none"]
        ( map
            (maybe "none" Fixture.showInteraction . Acp.interactionOfRequest)
            [ permission
            , call
                "session/request_permission"
                "{'toolCall':{'name':'edit_file','kind':'edit','title':'notes.md'}}"
            , call "fs/read_text_file" "{}"
            ]
        )
      assertEqual
        "replies"
        ( map
            Fixture.parse
            [ "{'outcome':{'outcome':'selected','optionId':'allow'}}"
            , "{'outcome':{'outcome':'selected','optionId':'deny'}}"
            , "{'outcome':{'outcome':'cancelled'}}"
            ]
        )
        ( map
            (Acp.serverResponse permission)
            [Interaction.Allow, Interaction.Deny, Interaction.Cancelled]
        )
      assertEqual
        "no matching option"
        (Fixture.parse "{'outcome':{'outcome':'cancelled'}}")
        ( Acp.serverResponse
            (call "session/request_permission" "{'options':[]}")
            Interaction.Allow
        )
  , testCase "tool calls are classified by their kind" $ do
      let update fields =
            showUpdate
              ( Acp.update
                  "s"
                  ( call
                      "session/update"
                      ( "{'sessionId':'s','update':{'sessionUpdate':'tool_call','toolCallId':'c','title':'t','status':'completed',"
                          <> fields
                          <> "}}"
                      )
                  )
              )
      assertEqual
        "effects"
        [ "tool c:t:completed:edits[a.py,b.py]"
        , "tool c:t:completed:edits[]"
        , "tool c:t:completed:inspects"
        , "tool c:t:completed:unclear"
        ]
        [ update "'kind':'edit','locations':[{'path':'a.py'},{'path':'b.py','line':3}]"
        , update "'kind':'delete'"
        , update "'kind':'read','locations':[{'path':'a.py'}]"
        , update "'kind':'execute'"
        ]
  , testCase "an executed command carries its command line, output and exit status" $ do
      let ran fields = case Acp.update
            "s"
            ( call
                "session/update"
                ( "{'sessionId':'s','update':{'sessionUpdate':'tool_call_update','toolCallId':'c','name':'run_command',"
                    <> fields
                    <> "}}"
                )
            ) of
            Acp.Tool tool -> Just (tool.status, tool.command, tool.output, tool.exit)
            _ -> Nothing
      assertEqual
        "started"
        (Just (ToolActivity.Running, Just "make test", Nothing, Nothing))
        ( ran
            "'status':'in_progress','kind':'execute','title':'make test','rawInput':{'CommandLine':'make test','WaitMsBeforeAsync':5000}"
        )
      assertEqual
        "completed"
        ( Just
            ( ToolActivity.Completed
            , Just "make test"
            , Just (ToolActivity.Whole "one\r\ntwo\r\n")
            , Just 2
            )
        )
        ( ran
            "'status':'completed','kind':'execute','rawInput':{'CommandLine':'make test'},'rawOutput':{'output':'Created At: now\\nCommand exited with code 2.\\n\\nCommand output:\\none\\r\\ntwo\\r\\n','exit_code':2}"
        )
      assertEqual
        "output without a heading"
        (Just (ToolActivity.Completed, Just "ls", Just (ToolActivity.Whole "plain"), Nothing))
        ( ran
            "'status':'completed','kind':'execute','rawInput':{'command':'ls'},'rawOutput':{'output':'plain'}"
        )
      assertEqual
        "another kind"
        (Just (ToolActivity.Completed, Nothing, Nothing, Nothing))
        ( ran
            "'status':'completed','kind':'read','rawInput':{'CommandLine':'x'},'rawOutput':{'output':'y','exit_code':0}"
        )
  ]
