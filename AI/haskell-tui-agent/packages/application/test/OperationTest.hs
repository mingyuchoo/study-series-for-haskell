module OperationTest (tests) where

import Application.Operation (Operation)
import Application.Operation qualified as Operation
import Data.Text (Text)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

run :: [Operation.Input Text Text] -> (Operation Text Text, [Operation.Release Text Text])
run inputs = (final, reverse released)
  where
    (final, released) = foldl advance (Operation.idle, []) inputs
    advance (state, releases) event =
      let (next, release) = Operation.step state event
       in (next, release : releases)

tests :: [TestTree]
tests =
  [ testCase "answer is released once" $ do
      let (state, released) =
            run [Operation.Started "c", Operation.Asked "a", Operation.Answered, Operation.Answered]
      assertEqual "running" Operation.Running {cancel = "c"} state
      assertEqual
        "released"
        [Operation.None, Operation.None, Operation.Answer "a", Operation.None]
        released
  , testCase "cancel returns to idle" $ do
      let (state, released) =
            run
              [ Operation.Started "c"
              , Operation.Asked "a"
              , Operation.Cancelled
              , Operation.Answered
              , Operation.Cancelled
              ]
      assertEqual "idle" Operation.Idle state
      assertEqual
        "released"
        [Operation.None, Operation.None, Operation.Cancel "c", Operation.None, Operation.None]
        released
  , testCase "finish discards pending question" $ do
      let (state, released) = run [Operation.Started "c", Operation.Asked "a", Operation.Finished]
      assertEqual "idle" Operation.Idle state
      assertBool "nothing released" (all (== Operation.None) released)
  , testCase "idle ignores questions" $
      assertEqual "idle" Operation.Idle (fst (run [Operation.Asked "a", Operation.Answered]))
  ]
