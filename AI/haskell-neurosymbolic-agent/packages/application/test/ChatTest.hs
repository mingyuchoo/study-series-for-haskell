module ChatTest (tests) where

import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Either (isLeft)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.Text qualified as Text
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

chat :: IORef [Prompt] -> Agent IO
chat prompts =
  Agent
    { provider = Provider.Claude
    , prompt = \prompt operator -> do
        modifyIORef' prompts (prompt :)
        count <- length <$> readIORef prompts
        operator.emit (Event.Text "hi")
        pure (Right Completion {sessionId = "s" <> Text.pack (show count), text = "hi"})
    }

handler :: Operator IO
handler = Operator.silent

turn :: Agent IO -> Conversation -> Text.Text -> IO Conversation
turn runtime conversation text =
  TakeTurn.run runtime handler conversation text
    >>= either (const (assertFailure "turn failed")) (pure . fst)

tests :: [TestTree]
tests =
  [ testCase "invalid prompt never reaches runtime" $ do
      prompts <- newIORef []
      outcome <-
        TakeTurn.ask
          (chat prompts)
          handler
          Prompt {text = "  ", sessionId = Nothing, options = Prompt.defaultOptions}
      assertBool "rejected" (isLeft outcome)
      calls <- readIORef prompts
      assertEqual "runtime calls" 0 (length calls)
  , testCase "send carries session between turns" $ do
      prompts <- newIORef []
      let runtime = chat prompts
      first <-
        turn runtime (Conversation.start Nothing Provider.Claude Prompt.defaultOptions) "one"
      second <- turn runtime first "two"
      sent <- readIORef prompts
      assertEqual "sessions sent" [Nothing, Just "s1"] (reverse (map (.sessionId) sent))
      assertEqual "latest session" (Just "s2") (Conversation.sessionId second)
      assertEqual "turns" 2 (length (Conversation.turns second))
  ]
