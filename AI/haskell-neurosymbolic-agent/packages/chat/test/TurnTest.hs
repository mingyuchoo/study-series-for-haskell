module TurnTest (tests) where

import Chat.Completion (Completion (..))
import Chat.Turn (Turn)
import Chat.Turn qualified as Turn
import Data.Text (Text)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase)

display :: Event -> Text
display = \case
  Event.Text text -> "text " <> text
  Event.Session identifier -> "session " <> identifier
  Event.Tool tool -> "tool " <> tool.id
  Event.Status _ -> "other"
  Event.Authorization {} -> "other"
  Event.Verification _ -> "other"

run :: [Turn.Signal] -> (Turn, [Text])
run signals = (state, map display events)
  where
    (state, events) = Turn.run Turn.start signals

completion :: Turn -> IO Completion
completion state = case Turn.outcome state of
  Just (Right completed) -> pure completed
  _ -> assertFailure "turn did not complete"

tests :: [TestTree]
tests =
  [ testCase "streamed text is the answer" $ do
      let (state, events) =
            run
              [ Turn.SessionOpened "s"
              , Turn.TextStreamed "Hel"
              , Turn.ToolReported
                  ToolActivity
                    { id = "t"
                    , name = Nothing
                    , status = ToolActivity.Running
                    , effect = Nothing
                    , subject = Nothing
                    , command = Nothing
                    , output = Nothing
                    , exit = Nothing
                    }
              , Turn.TextStreamed "lo"
              , Turn.Finished {sessionId = "s", summary = Just "ignored"}
              ]
      completed <- completion state
      assertEqual "text" "Hello" completed.text
      assertEqual "events" ["session s", "text Hel", "tool t", "text lo"] events
  , testCase "summary is used without streaming" $ do
      let (state, events) = run [Turn.Finished {sessionId = "s", summary = Just "short"}]
      completed <- completion state
      assertEqual "text" "short" completed.text
      assertEqual "events" ["text short"] events
  , testCase "failure is final" $ do
      let (state, events) = run [Turn.Broke Error.TimedOut, Turn.TextStreamed "late"]
      assertEqual "failed" (Just (Left Error.TimedOut)) (Turn.outcome state)
      assertEqual "events" [] events
  ]
