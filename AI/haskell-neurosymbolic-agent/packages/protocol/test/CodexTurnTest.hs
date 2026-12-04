module CodexTurnTest (tests) where

import Chat.Completion (Completion (..))
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Control.Monad (foldM)
import Data.Aeson (Value (Null, Object, String))
import Data.Either (isLeft)
import Data.Text (Text)
import Fixture qualified
import GHC.Stack (HasCallStack)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Protocol.CodexProtocol qualified as Codex
import Protocol.CodexRpc qualified as CodexRpc
import Protocol.CodexTurn qualified as Machine
import Protocol.JsonAccess qualified as Json
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

type Run = (Machine.State, [Text])

prompt :: Text -> Prompt
prompt text = Prompt {text, sessionId = Nothing, options = Prompt.defaultOptions}

showCommand :: Machine.Command -> Text
showCommand = \case
  Machine.CloseInput -> "close"
  Machine.Send json -> case (Json.member "method" json, Json.member "result" json) of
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

begin :: Run
begin = (state, map showCommand commands)
  where
    (state, commands) = Machine.start CodexRpc.empty "/work" (prompt "hello")

receive :: Run -> Text -> Run
receive run text = feed run (Machine.Received (Fixture.parse text))

outcome :: (HasCallStack) => Machine.State -> Either Error Completion
outcome state = case Machine.need state of
  Machine.Halt result -> result
  _ -> error "turn has not halted"

signedIn :: Text
signedIn = "{'id':1,'result':{'account':{'type':'chatgpt','email':'me@example.com'}}}"

opened :: Text
opened = "{'id':2,'result':{'thread':{'id':'codex-session'}}}"

started :: Text
started = "{'id':3,'result':{'turn':{'id':'turn1'}}}"

decide :: Run -> IO Run
decide (state, history) = case Machine.need state of
  Machine.Decision Interaction.CommandApproval {command} -> do
    assertEqual "command" (Just "ls") command
    pure (feed (state, history) (Machine.Decided Interaction.Allow))
  _ -> pure (state, history)

tests :: [TestTree]
tests =
  [ testCase "recorded turn completes" $ do
      recorded <- Fixture.messages "codex-turn.jsonl"
      let prepared =
            foldl
              receive
              begin
              [signedIn, "{'method':'stale/notice','params':{'threadId':'x'}}", opened, started]
      (state, history) <-
        foldM (\run json -> decide (feed run (Machine.Received json))) prepared recorded
      let completion = Fixture.ok (outcome state)
      assertEqual "session" "codex-session" completion.sessionId
      assertEqual "text" "Hello 세계" completion.text
      assertEqual
        "commands"
        [ "send account/read"
        , "send thread/start"
        , "session codex-session"
        , "send turn/start"
        , "tool cmd-1:ls:running:unclear"
        , Fixture.quoted "reply {'decision':'accept'}"
        , "tool cmd-1:ls:completed:unclear"
        , "text Hello "
        , "text 세계"
        ]
        history
  , testCase "signed-out account halts" $ do
      let (state, _) = receive begin "{'id':1,'result':{'account':null}}"
      Fixture.checkError "signed out" (Error.SignedOut Provider.Codex) (outcome state)
  , testCase "requests are refused while checking the account" $ do
      let (_, history) =
            receive begin "{'id':'q','method':'item/commandExecution/requestApproval','params':{}}"
      assertEqual "replies" 2 (length history)
  , testCase "unexpected response halts" $ do
      let (state, _) = receive begin "{'id':9,'result':{}}"
      Fixture.checkError
        "violation"
        (Error.ProtocolViolation "unexpected RPC response id")
        (outcome state)
  , testCase "notifications before the turn id are replayed" $ do
      let early =
            "{'method':'item/agentMessage/delta','params':{'threadId':'codex-session','turnId':'turn1','delta':'early'}}"
          (_, history) = foldl receive begin [signedIn, opened, early, started]
      assertEqual "replayed" "text early" (last history)
  , testCase "RPC book keeps order and bounds" $ do
      let call method = Codex.Call {method, params = Null}
          (one, first, _) = CodexRpc.request CodexRpc.empty (call "a")
          (two, second, _) = CodexRpc.request one (call "b")
          deferred = foldl (\book name -> Fixture.ok (CodexRpc.defer book (call name))) two ["x", "y"]
          full =
            iterate (\book -> Fixture.ok (CodexRpc.defer book (call "n"))) CodexRpc.empty
              !! CodexRpc.maxPending
      assertEqual "ids" (1, 2) (first, second)
      case CodexRpc.take deferred of
        Just (taken, _) -> assertEqual "fifo" "x" taken.method
        Nothing -> assertFailure "empty"
      assertEqual "discarded" Nothing (CodexRpc.take (CodexRpc.discard deferred))
      assertBool "bounded" (isLeft (CodexRpc.defer full (call "n")))
  ]
