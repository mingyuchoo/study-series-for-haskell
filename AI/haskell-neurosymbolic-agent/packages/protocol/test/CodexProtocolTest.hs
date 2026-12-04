module CodexProtocolTest (tests) where

import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (String), object)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Fixture qualified
import GHC.Stack (HasCallStack)
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model qualified as Model
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity (..))
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.CodexProtocol qualified as Codex
import Protocol.JsonAccess qualified as Json
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase)

classify :: Text -> Codex.Incoming
classify = Fixture.ok . Codex.classify . Fixture.parse

showIncoming :: Codex.Incoming -> Text
showIncoming = \case
  Codex.Response {id = number, outcome = Right result} ->
    Text.unwords ["response", Fixture.showText number, Json.render result]
  Codex.Response {id = number, outcome = Left failure} ->
    Text.unwords
      ["error", Fixture.showText number, Fixture.showText failure.code, failure.message]
  Codex.Notification call -> "notification " <> call.method
  Codex.ServerRequest {requestId, call} ->
    Text.unwords ["request", Json.render requestId, call.method]

showProgress :: Codex.LoginProgress -> Text
showProgress = \case
  Codex.Waiting -> "waiting"
  Codex.Succeeded -> "succeeded"
  Codex.Rejected reason -> "rejected " <> reason

resultOf :: (HasCallStack) => Value -> Value
resultOf message = case Fixture.ok (Codex.classify message) of
  Codex.Response {outcome = Right result} -> result
  other -> error ("expected a result, got " <> Text.unpack (showIncoming other))

prompt :: Maybe Text -> Maybe Text -> Prompt
prompt sessionId model =
  Prompt
    { text = "hello"
    , sessionId
    , options = Prompt.defaultOptions {Prompt.model = model}
    }

showTurnEvent :: Codex.TurnEvent -> Text
showTurnEvent = \case
  Codex.AgentText text -> "text " <> text
  Codex.Tool tool -> "tool " <> Fixture.showTool tool
  Codex.TurnCompleted -> "completed"
  Codex.TurnFailed reason -> "failed " <> reason
  Codex.Unrelated -> "unrelated"

notificationEvent :: Value -> Maybe Text
notificationEvent message = case Fixture.ok (Codex.classify message) of
  Codex.Notification call -> Just (showTurnEvent (Codex.turnEvent "codex-session" "turn1" call))
  _ -> Nothing

serverRequest :: Value -> Maybe Codex.Call
serverRequest message = case Fixture.ok (Codex.classify message) of
  Codex.ServerRequest {call} -> Just call
  _ -> Nothing

tests :: [TestTree]
tests =
  [ testCase "messages are classified" $
      assertEqual
        "classified"
        [ Fixture.quoted "response 1 {'userAgent':'x'}"
        , "error 2 -32600 bad"
        , "notification account/login/completed"
        , Fixture.quoted "request 'approval-1' item/commandExecution/requestApproval"
        ]
        ( map
            (showIncoming . classify)
            [ "{'id':1,'result':{'userAgent':'x'}}"
            , "{'id':2,'error':{'code':-32600,'message':'bad'}}"
            , "{'method':'account/login/completed','params':{}}"
            , "{'id':'approval-1','method':'item/commandExecution/requestApproval','params':{}}"
            ]
        )
  , testCase "malformed responses are violations" $ do
      Fixture.checkError
        "id"
        (Error.ProtocolViolation "unexpected RPC response id")
        (Codex.classify (Fixture.parse "{'id':'x','result':{}}"))
      Fixture.checkError
        "result"
        (Error.ProtocolViolation "RPC response has no result")
        (Codex.classify (Fixture.parse "{'id':1}"))
  , testCase "requests are encoded" $ do
      assertEqual
        "initialize"
        ( Fixture.parse
            "{'id':1,'method':'initialize','params':{'clientInfo':{'name':'haskell_agent','title':'Haskell Agent','version':'0.1.0'}}}"
        )
        (Codex.request 1 (Codex.initialize "0.1.0"))
      assertEqual
        "initialized"
        (Fixture.parse "{'method':'initialized','params':{}}")
        (Codex.notification Codex.initialized)
      assertEqual
        "unsupported"
        ( Fixture.parse
            "{'id':'r','error':{'code':-32601,'message':'Client method is not supported'}}"
        )
        (Codex.methodNotSupported (String "r"))
  , testCase "account status reflects account" $ do
      let status = Fixture.ok . Codex.accountStatus . Fixture.parse
          signedIn = status "{'account':{'type':'chatgpt','email':'me@example.com'}}"
      assertEqual "signed out" False (status "{'account':null}").authenticated
      assertEqual
        "signed in"
        (True, Just "me@example.com")
        (signedIn.authenticated, signedIn.account)
  , testCase "login start is decoded" $ do
      let browser =
            Fixture.ok . Codex.loginStarted False $
              Fixture.parse
                "{'loginId':'login-1','authUrl':'https://auth.openai.com/authorize?state=x'}"
          device =
            Fixture.ok . Codex.loginStarted True $
              Fixture.parse
                "{'loginId':'login-1','verificationUrl':'https://auth.openai.com/codex/device','userCode':'ABCD'}"
      assertEqual
        "browser"
        ("login-1", "https://auth.openai.com/authorize?state=x")
        (browser.loginId, browser.url)
      assertEqual "code" (Just "ABCD") device.userCode
  , testCase "untrusted login URL is rejected" $
      Fixture.checkError
        "url"
        (Error.LoginFailed "unexpected sign-in URL origin")
        ( Codex.loginStarted False $
            Fixture.parse "{'loginId':'login-1','authUrl':'https://evil.test/authorize'}"
        )
  , testCase "login progress matches login id" $ do
      let progress params =
            showProgress $
              Codex.loginProgress
                "login-1"
                Codex.Call {method = "account/login/completed", params = Fixture.parse params}
      assertEqual
        "progress"
        ["waiting", "succeeded", "rejected login was not approved", "rejected denied"]
        [ progress "{'loginId':'other','success':true}"
        , progress "{'loginId':'login-1','success':true}"
        , progress "{'loginId':'login-1','success':false}"
        , progress "{'loginId':'login-1','success':false,'error':'denied'}"
        ]
  , testCase "recorded model pages are followed" $ do
      recorded <- Fixture.messages "codex-models.jsonl"
      let pages = map (Fixture.ok . Codex.modelPage . resultOf) recorded
      assertEqual
        "models"
        [("first", "First"), ("second", "second")]
        [(model.id, model.name) | page <- pages, model <- page.models]
      assertEqual
        "cursors"
        [Just "page2", Nothing]
        (map (Fixture.ok . Codex.nextCursor Nothing 1) pages)
  , testCase "repeated cursor is rejected" $ do
      let page = Codex.ModelPage {models = [], nextCursor = Just "page2"}
      Fixture.checkError
        "repeat"
        (Error.ProtocolViolation "invalid model pagination")
        (Codex.nextCursor (Just "page2") 1 page)
      Fixture.checkError
        "limit"
        (Error.ProtocolViolation "invalid model pagination")
        (Codex.nextCursor Nothing Codex.maxModels page)
  , testCase "threads start or resume" $ do
      let started = Codex.threadOpen "/work" (prompt Nothing Nothing)
          resumed = Codex.threadOpen "/work" (prompt (Just "t1") (Just "gpt"))
      assertEqual "start" "thread/start" started.method
      assertEqual
        "start params"
        (Fixture.parse "{'cwd':'/work','approvalPolicy':'untrusted','sandbox':'read-only'}")
        started.params
      assertEqual "resume" "thread/resume" resumed.method
      assertEqual
        "resume params"
        ( Fixture.parse
            "{'cwd':'/work','approvalPolicy':'untrusted','sandbox':'read-only','model':'gpt','threadId':'t1'}"
        )
        resumed.params
  , testCase "threads carry the system prompt as developer instructions" $ do
      let configured systemPrompt sessionId =
            (prompt sessionId Nothing)
              { Prompt.options = Prompt.defaultOptions {Prompt.systemPrompt}
              }
          started = Codex.threadOpen "/work" (configured (Just "Be brief.") Nothing)
          resumed = Codex.threadOpen "/work" (configured (Just "Be brief.") (Just "t1"))
      assertEqual
        "start params"
        ( Fixture.parse
            "{'cwd':'/work','approvalPolicy':'untrusted','sandbox':'read-only','developerInstructions':'Be brief.'}"
        )
        started.params
      assertEqual
        "resume params"
        ( Fixture.parse
            "{'cwd':'/work','approvalPolicy':'untrusted','sandbox':'read-only','threadId':'t1','developerInstructions':'Be brief.'}"
        )
        resumed.params
  , testCase "recorded turn is scoped" $ do
      recorded <- Fixture.messages "codex-turn.jsonl"
      assertEqual
        "events"
        [ "unrelated"
        , "unrelated"
        , "tool cmd-1:ls:running:unclear"
        , "tool cmd-1:ls:completed:unclear"
        , "unrelated"
        , "text Hello "
        , "text 세계"
        , "unrelated"
        , "completed"
        ]
        (mapMaybe notificationEvent recorded)
  , testCase "failed turn reports reason" $ do
      let event params =
            showTurnEvent $
              Codex.turnEvent
                "codex-session"
                "turn1"
                Codex.Call {method = "turn/completed", params = Fixture.parse params}
      assertEqual
        "failed"
        "failed fixture failure"
        ( event
            "{'threadId':'codex-session','turn':{'id':'turn1','status':'failed','error':{'message':'fixture failure'}}}"
        )
      assertEqual
        "interrupted"
        "failed failed or interrupted"
        (event "{'threadId':'codex-session','turn':{'id':'turn1','status':'interrupted'}}")
  , testCase "command approval round trip" $ do
      recorded <- Fixture.messages "codex-turn.jsonl"
      case mapMaybe serverRequest recorded of
        [call] -> do
          assertEqual
            "interaction"
            (Just "command ls (list files)")
            (Fixture.showInteraction <$> Fixture.ok (Codex.interactionOfRequest call))
          assertEqual
            "decisions"
            ( map
                Fixture.parse
                ["{'decision':'accept'}", "{'decision':'decline'}", "{'decision':'cancel'}"]
            )
            ( map
                (Codex.serverResponse call)
                [Interaction.Allow, Interaction.Deny, Interaction.Cancelled]
            )
        calls -> assertFailure ("expected one server request, got " <> show (length calls))
  , testCase "user input round trip" $ do
      let call =
            Codex.Call
              { method = "item/tool/requestUserInput"
              , params =
                  Fixture.parse
                    "{'questions':[{'id':'q1','question':'Pick?','options':[{'label':'A'},{'label':'B'}]}]}"
              }
      assertEqual
        "interaction"
        (Just "questions q1?[A|B]")
        (Fixture.showInteraction <$> Fixture.ok (Codex.interactionOfRequest call))
      assertEqual
        "answers"
        (Fixture.parse "{'answers':{'q1':{'answers':['B']}}}")
        (Codex.serverResponse call (Interaction.Answers [("q1", ["B"])]))
      assertEqual
        "declined"
        (Fixture.parse "{'answers':{}}")
        (Codex.serverResponse call Interaction.Deny)
  , testCase "unsupported requests are reported" $
      assertEqual
        "unsupported"
        Nothing
        ( Fixture.ok . Codex.interactionOfRequest $
            Codex.Call {method = "item/permissions/requestApproval", params = object []}
        )
  , testCase "items are classified by what they do to files" $ do
      let event item =
            showTurnEvent $
              Codex.turnEvent
                "t"
                "u"
                Codex.Call
                  { method = "item/completed"
                  , params = Fixture.parse ("{'threadId':'t','turnId':'u','item':" <> item <> "}")
                  }
      assertEqual
        "effects"
        [ "tool f:fileChange:completed:edits[a.py,b.py]"
        , "tool f:fileChange:completed:edits[]"
        , "tool w:webSearch:completed:inspects"
        , "tool c:make:completed:unclear"
        ]
        [ event
            "{'type':'fileChange','id':'f','status':'completed','changes':[{'path':'a.py','kind':'update'},{'path':'b.py','kind':'add'}]}"
        , event "{'type':'fileChange','id':'f','status':'completed'}"
        , event "{'type':'webSearch','id':'w'}"
        , event "{'type':'commandExecution','id':'c','command':'make','status':'completed'}"
        ]
  , testCase "a command execution carries its command, output and exit status" $ do
      let ran method params = case Codex.turnEvent "t" "u" Codex.Call {method, params = Fixture.parse params} of
            Codex.Tool tool -> Just (tool.id, tool.status, tool.command, tool.output, tool.exit)
            _ -> Nothing
      assertEqual
        "started"
        (Just ("c", ToolActivity.Running, Just "/bin/bash -lc make", Nothing, Nothing))
        ( ran
            "item/started"
            "{'threadId':'t','turnId':'u','item':{'type':'commandExecution','id':'c','command':'/bin/bash -lc make','status':'inProgress','aggregatedOutput':null,'exitCode':null}}"
        )
      assertEqual
        "piece"
        (Just ("c", ToolActivity.Running, Nothing, Just (ToolActivity.Piece "half a li"), Nothing))
        ( ran
            "item/commandExecution/outputDelta"
            "{'threadId':'t','turnId':'u','itemId':'c','delta':'half a li'}"
        )
      assertEqual
        "completed"
        ( Just
            ("c", ToolActivity.Failed, Just "make", Just (ToolActivity.Whole "one\ntwo\n"), Just 2)
        )
        ( ran
            "item/completed"
            "{'threadId':'t','turnId':'u','item':{'type':'commandExecution','id':'c','command':'make','status':'failed','aggregatedOutput':'one\\ntwo\\n','exitCode':2}}"
        )
      assertEqual
        "no output"
        (Just ("c", ToolActivity.Completed, Just "true", Nothing, Just 0))
        ( ran
            "item/completed"
            "{'threadId':'t','turnId':'u','item':{'type':'commandExecution','id':'c','command':'true','status':'completed','aggregatedOutput':'','exitCode':0}}"
        )
      assertEqual
        "another kind"
        (Just ("f", ToolActivity.Completed, Nothing, Nothing, Nothing))
        ( ran
            "item/completed"
            "{'threadId':'t','turnId':'u','item':{'type':'fileChange','id':'f','status':'completed','aggregatedOutput':'x','exitCode':0}}"
        )
      assertEqual
        "piece without an item"
        Nothing
        (ran "item/commandExecution/outputDelta" "{'threadId':'t','turnId':'u','delta':'x'}")
  ]
