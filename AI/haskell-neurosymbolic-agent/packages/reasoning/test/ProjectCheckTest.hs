module ProjectCheckTest (tests) where

import Data.Either (isLeft)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Stack (HasCallStack)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.ProjectCheck (Command, Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

command :: (HasCallStack) => Text -> Command
command = either (error . show) id . ProjectCheck.admit

exited :: Int -> [Text] -> Run
exited status output = Run {ending = ProjectCheck.Exited status, seconds = 3, output}

tests :: [TestTree]
tests =
  [ testCase "a command is a program and its arguments" $ do
      let admitted = command "  cabal   test all "
      assertEqual "program" "cabal" (ProjectCheck.program admitted)
      assertEqual "arguments" ["test", "all"] (ProjectCheck.arguments admitted)
      assertEqual "shown" "cabal test all" (ProjectCheck.toText admitted)
  , testCase "empty, long and multi-line commands are refused" $ do
      assertBool "empty" (isLeft (ProjectCheck.admit "   "))
      assertBool "line break" (isLeft (ProjectCheck.admit "make\nrm -rf x"))
      assertBool
        "long"
        (isLeft (ProjectCheck.admit (Text.replicate (ProjectCheck.maxCommandLength + 1) "a")))
  , testCase "exit status zero passes" $
      assertEqual
        "passed"
        Activity.Passed {command = "make test", seconds = 3}
        (ProjectCheck.verdict (command "make test") (exited 0 ["noise"]))
  , testCase "another exit status fails with the end of the output" $ do
      let output = ["line " <> Text.pack (show index) | index <- [1 .. 50 :: Int]]
      case ProjectCheck.verdict (command "make test") (exited 2 output) of
        Activity.Broken {command = shown, status, output = kept} -> do
          assertEqual "command" "make test" shown
          assertEqual "status" 2 status
          assertEqual "count" ProjectCheck.maxOutputLines (length kept)
          assertEqual "last" (Just "line 50") (lookup 1 (zip [1 :: Int ..] (reverse kept)))
        other -> assertBool (show other) False
  , testCase "output is made legible" $
      case ProjectCheck.verdict
        (command "t")
        (exited 1 ["\ESC[31mFAIL\ESC[0m\tx", "", Text.replicate 500 "y", "a\ESCb\BELc"]) of
        Activity.Broken {output} ->
          assertEqual
            "legible"
            ["FAIL x", Text.replicate ProjectCheck.maxLineLength "y", "abc"]
            output
        other -> assertBool (show other) False
  , testCase "a run that did not end is reported as such" $
      assertEqual
        "overran"
        Activity.Overran {command = "t", seconds = 9}
        ( ProjectCheck.verdict
            (command "t")
            Run {ending = ProjectCheck.Expired, seconds = 9, output = []}
        )
  , testCase "only a failed check is passed on to the agent" $ do
      assertBool
        "passed"
        (isNothing (ProjectCheck.briefing Activity.Passed {command = "t", seconds = 1}))
      let failed =
            ProjectCheck.briefing
              Activity.Broken {command = "make test", status = 2, seconds = 1, output = ["boom"]}
      assertBool "names the command" (maybe False (Text.isInfixOf "`make test`") failed)
      assertBool "says who ran it" (maybe False (Text.isInfixOf "run by the harness") failed)
      assertBool "carries the output" (maybe False (Text.isInfixOf "\nboom\n") failed)
      assertBool
        "timeout"
        ( maybe
            False
            (Text.isInfixOf "did not finish within 9 seconds")
            (ProjectCheck.briefing Activity.Overran {command = "t", seconds = 9})
        )
  , testCase "the report goes before the message" $ do
      assertEqual "none" "fix it" (ProjectCheck.attach Nothing "fix it")
      assertEqual "some" "report\n\nfix it" (ProjectCheck.attach (Just "report") "fix it")
  ]
