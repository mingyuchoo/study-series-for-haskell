module ClaudeTurnTest (tests) where

import Chat.Completion (Completion (..))
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (String))
import Data.Text (Text)
import Fixture qualified
import GHC.Stack (HasCallStack)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Protocol.ClaudeTurn qualified as Machine
import Protocol.JsonAccess qualified as Json
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase)

type Run = (Machine.State, [Text])

prompt :: Text -> Prompt
prompt text = Prompt {text, sessionId = Nothing, options = Prompt.defaultOptions}

showCommand :: Machine.Command -> Text
showCommand = \case
  Machine.Send json -> case Json.member "type" json of
    String kind -> "send " <> kind
    _ -> "send ?"
  Machine.Emit (Event.Text text) -> "text " <> text
  Machine.Emit (Event.Session session) -> "session " <> session
  Machine.Emit (Event.Tool tool) -> "tool " <> Fixture.showTool tool
  Machine.Emit _ -> "event"
  Machine.CloseInput -> "close"

feed :: Run -> Machine.Input -> Run
feed (state, history) event = (next, history <> map showCommand commands)
  where
    (next, commands) = Machine.step state event

begin :: Run
begin = (state, map showCommand commands)
  where
    (state, commands) = Machine.start (prompt "hello")

receiveAll :: Run -> [Value] -> Run
receiveAll = foldl (\run json -> feed run (Machine.Received json))

outcome :: (HasCallStack) => Machine.State -> Either Error Completion
outcome state = case Machine.need state of
  Machine.Halt result -> result
  _ -> error "turn has not halted"

initializedMessage :: Text
initializedMessage =
  "{'type':'control_response','response':{'subtype':'success','request_id':'initialize'}}"

tests :: [TestTree]
tests =
  [ testCase "recorded turn completes after exit" $ do
      recorded <- Fixture.messages "claude-turn.jsonl"
      let (state, history) = receiveAll begin recorded
      assertEqual "awaits exit" Machine.Exit (Machine.need state)
      let (final, finalHistory) = feed (state, history) (Machine.Exited (Right ()))
          completion = Fixture.ok (outcome final)
      assertEqual "session" "claude-session" completion.sessionId
      assertEqual "text" "Hello 세계" completion.text
      assertEqual
        "commands"
        [ "send control_request"
        , "send user"
        , "session claude-session"
        , "tool tool-1:Bash:pending:unclear"
        , "tool tool-1:Bash:running:unclear"
        , "tool tool-1:-:completed:-"
        , "text Hello "
        , "text 세계"
        , "close"
        ]
        finalHistory
  , testCase "early messages are held until initialized" $ do
      let (_, history) =
            receiveAll begin $
              map
                Fixture.parse
                [ "{'type':'system','subtype':'init','session_id':'s'}"
                , initializedMessage
                ]
      assertEqual "commands" ["send control_request", "send user", "session s"] history
  , testCase "permission requests wait for a decision" $ do
      recorded <- Fixture.messages "claude-turn.jsonl"
      let request =
            Fixture.parse
              "{'type':'control_request','request_id':'r1','request':{'subtype':'can_use_tool','tool_name':'Bash','input':{'command':'ls'}}}"
          (state, _) = receiveAll begin (take 1 recorded <> [request])
      case Machine.need state of
        Machine.Decision Interaction.ToolPermission {tool} -> assertEqual "tool" "Bash" tool
        _ -> assertFailure "expected a decision"
      let (resumed, commands) = Machine.step state (Machine.Decided Interaction.Allow)
      assertEqual "resumed" Machine.Message (Machine.need resumed)
      case commands of
        [Machine.Send json] ->
          assertEqual
            "behavior"
            (String "allow")
            (Json.path ["response", "response", "behavior"] json)
        _ -> assertFailure "expected one response"
  , testCase "unstreamed result becomes the answer" $ do
      let (state, history) =
            receiveAll begin $
              map
                Fixture.parse
                [ initializedMessage
                , "{'type':'result','subtype':'success','result':'only','session_id':'s'}"
                ]
          (final, _) = feed (state, history) (Machine.Exited (Right ()))
      assertEqual "text" "only" (Fixture.ok (outcome final)).text
      assertEqual "commands" ["send control_request", "send user", "text only", "close"] history
  , testCase "failed result halts" $ do
      let (state, _) =
            receiveAll begin $
              map
                Fixture.parse
                [ initializedMessage
                , "{'type':'result','subtype':'error_max_turns','is_error':true,'result':'limit'}"
                ]
      Fixture.checkError "failure" (Error.TurnFailed "limit") (outcome state)
  ]
