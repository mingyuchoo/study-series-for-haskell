module AntigravityTurnTest (tests) where

import Chat.AntigravityMode qualified as AntigravityMode
import Chat.Completion (Completion (..))
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Control.Monad (foldM)
import Data.Aeson (Value (Null, Object, String))
import Data.Text (Text)
import Fixture qualified
import GHC.Stack (HasCallStack)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Protocol.AntigravityTurn qualified as Machine
import Protocol.CodexRpc qualified as CodexRpc
import Protocol.JsonAccess qualified as Json
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

type Run = (Machine.State, [Text])

prompt :: Maybe Text -> Maybe Text -> Text -> Prompt
prompt sessionId model text =
  Prompt {text, sessionId, options = Prompt.defaultOptions {Prompt.model = model}}

fresh :: Prompt
fresh = prompt Nothing Nothing "hello"

instructed :: Maybe Text -> Prompt
instructed sessionId =
  (prompt sessionId Nothing "hello")
    { Prompt.options = Prompt.defaultOptions {Prompt.systemPrompt = Just "Be brief."}
    }

sentPrompt :: Prompt -> Text -> Maybe Text
sentPrompt request reply =
  case [ json | Machine.Send json <- commands, Json.member "method" json == String "session/prompt"
       ] of
    [json] -> Json.string (Json.member "text" (head' (Json.path ["params", "prompt"] json)))
    _ -> Nothing
  where
    (state, _) = Machine.start CodexRpc.empty "/work" request
    (configuring, first) = Machine.step state (Machine.Received (Fixture.parse reply))
    (_, second) =
      Machine.step
        configuring
        (Machine.Received (Fixture.parse "{'jsonrpc':'2.0','id':2,'result':{}}"))
    commands = first <> second
    head' value = maybe Null (foldr const Null) (Json.list value)

showCommand :: Machine.Command -> Text
showCommand = \case
  Machine.CloseInput -> "close"
  Machine.Send json
    | Json.member "jsonrpc" json /= String "2.0" -> "send without envelope"
    | otherwise -> case (Json.member "method" json, Json.member "result" json) of
        (String method, _) -> "send " <> method
        (Null, result@(Object _)) -> "reply " <> Json.render result
        _ -> "send " <> Json.render json
  Machine.Emit (Event.Text text) -> "text " <> text
  Machine.Emit (Event.Session session) -> "session " <> session
  Machine.Emit (Event.Tool tool) -> "tool " <> Fixture.showTool tool
  Machine.Emit _ -> "event"

feed :: Run -> Machine.Input -> Run
feed (state, history) event = (next, history <> map showCommand commands)
  where
    (next, commands) = Machine.step state event

begin :: Prompt -> Run
begin request = (state, map showCommand commands)
  where
    (state, commands) = Machine.start CodexRpc.empty "/work" request

receive :: Run -> Text -> Run
receive run text = feed run (Machine.Received (Fixture.parse text))

outcome :: (HasCallStack) => Machine.State -> Either Error Completion
outcome state = case Machine.need state of
  Machine.Halt result -> result
  _ -> error "turn has not halted"

opened :: Text
opened = "{'jsonrpc':'2.0','id':1,'result':{'sessionId':'agy-session'}}"

decide :: Interaction.Response -> Run -> IO Run
decide response (state, history) = case Machine.need state of
  Machine.Decision Interaction.CommandApproval {command} -> do
    assertEqual "command" (Just "ls") command
    pure (feed (state, history) (Machine.Decided response))
  _ -> pure (state, history)

tests :: [TestTree]
tests =
  [ testCase "recorded turn completes" $ do
      recorded <- Fixture.messages "antigravity-turn.jsonl"
      (state, history) <-
        foldM
          (\run json -> decide Interaction.Allow (feed run (Machine.Received json)))
          (receive (begin fresh) opened)
          recorded
      let completion = Fixture.ok (outcome state)
      assertEqual "session" "agy-session" completion.sessionId
      assertEqual "text" "Hello 세계" completion.text
      assertEqual
        "commands"
        [ "send session/new"
        , "session agy-session"
        , "send session/prompt"
        , "tool call-1:ls:running:unclear"
        , "tool call-1:ls:pending:unclear"
        , "reply "
            <> Json.render (Fixture.parse "{'outcome':{'outcome':'selected','optionId':'allow'}}")
        , "tool call-1:ls:completed:unclear"
        , "text Hello "
        , "text 세계"
        ]
        history
  , testCase "resumed session selects the model" $ do
      let (_, history) =
            foldl
              receive
              (begin (prompt (Just "agy-session") (Just "gemini") "hello"))
              ["{'id':1,'result':{}}", "{'id':2,'result':{}}", "{'id':3,'result':{}}"]
      assertEqual
        "commands"
        [ "send session/resume"
        , "session agy-session"
        , "send session/set_mode"
        , "send session/set_model"
        , "send session/prompt"
        ]
        history
  , testCase "new sessions frame the system prompt before the message" $ do
      assertEqual
        "new"
        (Just "<system-instructions>\nBe brief.\n</system-instructions>\n\nhello")
        (sentPrompt (instructed Nothing) opened)
      assertEqual
        "resumed"
        (Just "hello")
        (sentPrompt (instructed (Just "agy-session")) "{'jsonrpc':'2.0','id':1,'result':{}}")
      assertEqual "without" (Just "hello") (sentPrompt fresh opened)
  , testCase "signed-out session halts" $ do
      let (state, _) =
            receive
              (begin fresh)
              "{'id':1,'error':{'code':-32000,'message':'Authentication required'}}"
      Fixture.checkError "signed out" (Error.SignedOut Provider.Antigravity) (outcome state)
  , testCase "other stop reasons fail the turn" $ do
      let (state, _) =
            foldl receive (begin fresh) [opened, "{'id':2,'result':{'stopReason':'refusal'}}"]
      Fixture.checkError
        "refusal"
        (Error.TurnFailed "Antigravity turn stopped: refusal")
        (outcome state)
  , testCase "requests outside the prompt are refused" $ do
      let (state, history) =
            receive (begin fresh) "{'id':'q','method':'session/request_permission','params':{}}"
      assertEqual "replies" 2 (length history)
      assertBool "enveloped" ("send without envelope" `notElem` history)
      assertEqual "still waiting" Machine.Message (Machine.need state)
  , testCase "early updates are ignored" $ do
      let early =
            "{'method':'session/update','params':{'sessionId':'agy-session','update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':'history'}}}}"
          (_, history) = foldl receive (begin fresh) [early, opened]
      assertBool "no history" ("text history" `notElem` history)
  , testCase "unexpected response halts" $ do
      let (state, _) = receive (begin fresh) "{'id':9,'result':{}}"
      Fixture.checkError
        "violation"
        (Error.ProtocolViolation "unexpected RPC response id")
        (outcome state)
  , testCase "the mode is set before the prompt unless a new session keeps the default" $ do
      let moded sessionId mode =
            (prompt sessionId Nothing "hello")
              { Prompt.options = Prompt.defaultOptions {Prompt.antigravityMode = mode}
              }
          sent request =
            snd (foldl receive (begin request) [opened, "{'jsonrpc':'2.0','id':2,'result':{}}"])
          modeOf request =
            [ Json.member "params" json
            | Machine.Send json <-
                snd
                  ( Machine.step
                      (fst (Machine.start CodexRpc.empty "/work" request))
                      (Machine.Received (Fixture.parse opened))
                  )
            , Json.member "method" json == String "session/set_mode"
            ]
      assertEqual
        "new, default"
        ["send session/new", "session agy-session", "send session/prompt"]
        (take 3 (sent (moded Nothing AntigravityMode.Default)))
      assertEqual
        "new, chosen"
        [ "send session/new"
        , "session agy-session"
        , "send session/set_mode"
        , "send session/prompt"
        ]
        (sent (moded Nothing AntigravityMode.Auto))
      assertEqual
        "resumed, default"
        [ "send session/resume"
        , "session agy-session"
        , "send session/set_mode"
        , "send session/prompt"
        ]
        (sent (moded (Just "agy-session") AntigravityMode.Default))
      assertEqual
        "request"
        [Fixture.parse "{'sessionId':'agy-session','modeId':'accept-edits'}"]
        (modeOf (moded Nothing AntigravityMode.AcceptEdits))
  , testCase "a mode the runtime refuses stops the turn before the prompt" $ do
      let request =
            (prompt Nothing Nothing "hello")
              { Prompt.options = Prompt.defaultOptions {Prompt.antigravityMode = AntigravityMode.Plan}
              }
          (state, history) =
            foldl
              receive
              (begin request)
              [ opened
              , "{'jsonrpc':'2.0','id':2,'error':{'code':-32602,'message':'Unknown mode: plan'}}"
              ]
      assertBool "halted" (either (const True) (const False) (outcome state))
      assertEqual
        "commands"
        ["send session/new", "session agy-session", "send session/set_mode"]
        history
  ]
