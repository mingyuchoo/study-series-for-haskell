module ConversationTest (tests) where

import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Prompt qualified as Prompt
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

start :: Conversation
start = Conversation.start Nothing Provider.Claude Prompt.defaultOptions

tests :: [TestTree]
tests =
  [ testCase "first prompt has no session" $ do
      let prompt = Conversation.prompt start "hello"
      assertEqual "session" Nothing prompt.sessionId
      assertEqual "text" "hello" prompt.text
  , testCase "recorded turns resume the session" $ do
      let first = Conversation.record start "one" Completion {sessionId = "s1", text = "1"}
          second = Conversation.record first "two" Completion {sessionId = "s2", text = "2"}
      assertEqual "prompt session" (Just "s2") (Conversation.prompt second "three").sessionId
      assertEqual
        "turns"
        [("one", "1"), ("two", "2")]
        (map (\turn -> (turn.user, turn.assistant)) (Conversation.turns second))
  , testCase "reset starts a new session" $ do
      let conversation =
            Conversation.reset $
              Conversation.record start "one" Completion {sessionId = "s1", text = "1"}
      assertEqual "session" Nothing (Conversation.sessionId conversation)
      assertEqual "turns" 0 (length (Conversation.turns conversation))
  , testCase "model change applies to next prompt" $ do
      let conversation = Conversation.withModel start (Just "opus")
      assertEqual "model" (Just "opus") (Conversation.prompt conversation "x").options.model
  , testCase "resumed conversation continues session" $ do
      let conversation =
            Conversation.start (Just "earlier") Provider.Codex Prompt.defaultOptions
      assertEqual "session" (Just "earlier") (Conversation.prompt conversation "x").sessionId
  ]
