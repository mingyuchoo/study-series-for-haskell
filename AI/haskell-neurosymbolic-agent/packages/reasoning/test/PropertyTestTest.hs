module PropertyTestTest (tests) where

import Data.Either (isLeft)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Stack (HasCallStack)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.ProjectCheck (Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.PropertyTest (Runner)
import Reasoning.PropertyTest qualified as PropertyTest
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

runner :: (HasCallStack) => Runner
runner = either (error . show) id (PropertyTest.admitRunner "py python3 -B")

claim :: (HasCallStack) => Claim
claim = either (error . show) id (Claim.validate "mean is bounded")

exited :: Int -> [Text] -> Run
exited status output = Run {ending = ProjectCheck.Exited status, seconds = 2, output}

tests :: [TestTree]
tests =
  [ testCase "a runner is an extension and a command" $ do
      assertEqual "file" "haskell-agent-property.py" (PropertyTest.fileName runner)
      assertEqual
        "invocation"
        "python3 -B haskell-agent-property.py"
        (PropertyTest.runnerText runner)
      assertEqual
        "arguments"
        ["-B", "haskell-agent-property.py"]
        (ProjectCheck.arguments (PropertyTest.invocation runner))
  , testCase "an extension that could leave the directory is refused" $ do
      assertBool "no command" (isLeft (PropertyTest.admitRunner "py"))
      assertBool "empty" (isLeft (PropertyTest.admitRunner ""))
      assertBool "path" (isLeft (PropertyTest.admitRunner "../x python3"))
      assertBool "dot" (isLeft (PropertyTest.admitRunner "p.y python3"))
      assertBool "long" (isLeft (PropertyTest.admitRunner "abcdefghi python3"))
  , testCase "the program is the last property block" $ do
      assertEqual
        "last"
        (Just "second")
        ( PropertyTest.extract
            "```property\nfirst\n```\ntext\n```python\nother\n```\n```property\nsecond\n```\n"
        )
      assertBool "none" (isNothing (PropertyTest.extract "```python\nprint(1)\n```"))
  , testCase "empty, long and binary programs are refused" $ do
      assertEqual
        "kept with one final line break"
        (Right "print(1)\n")
        (PropertyTest.programText <$> PropertyTest.admitProgram "print(1)\n\n")
      assertBool "empty" (isLeft (PropertyTest.admitProgram "  \n"))
      assertBool "nul" (isLeft (PropertyTest.admitProgram "a\NULb"))
      assertBool
        "long"
        (isLeft (PropertyTest.admitProgram (Text.replicate (PropertyTest.maxProgramBytes + 1) "a")))
  , testCase "the request names the file, the command and the marker" $ do
      let asked = PropertyTest.request runner claim
      assertBool "claim" (Text.isInfixOf "Claim: mean is bounded" asked)
      assertBool "file" (Text.isInfixOf "haskell-agent-property.py" asked)
      assertBool "command" (Text.isInfixOf "`python3 -B haskell-agent-property.py`" asked)
      assertBool "marker" (Text.isInfixOf "`COUNTEREXAMPLE:`" asked)
      assertBool "label" (Text.isInfixOf "labelled `property`" asked)
      assertBool "real code" (Text.isInfixOf "Do not copy or reimplement it" asked)
  , testCase "exit status zero means no counterexample was found" $
      assertEqual
        "unrefuted"
        Activity.Unrefuted {claim = "mean is bounded", seconds = 2, output = ["b", "c", "d"]}
        (PropertyTest.verdict claim (exited 0 ["a", "b", "c", "d"]))
  , testCase "a failing run with the marker is a counterexample from the marker on" $
      assertEqual
        "countered"
        Activity.Countered
          { claim = "mean is bounded"
          , seconds = 2
          , output = ["  COUNTEREXAMPLE: values=[]", "returned nan"]
          }
        ( PropertyTest.verdict
            claim
            (exited 1 ["checking", "  COUNTEREXAMPLE: values=[]", "returned nan"])
        )
  , testCase "a failing run without the marker is not a counterexample" $
      case PropertyTest.verdict claim (exited 1 ["Traceback", "ImportError: calc"]) of
        Activity.Untested {reason, output} -> do
          assertBool "reason" (Text.isInfixOf "status 1 without reporting" reason)
          assertEqual "output" ["Traceback", "ImportError: calc"] output
        other -> assertBool (show other) False
  , testCase "a marker printed by a passing run is not a counterexample" $
      case PropertyTest.verdict claim (exited 0 ["COUNTEREXAMPLE: none"]) of
        Activity.Unrefuted {} -> pure ()
        other -> assertBool (show other) False
  , testCase "a run that did not end is not tested" $
      case PropertyTest.verdict claim Run {ending = ProjectCheck.Expired, seconds = 9, output = []} of
        Activity.Untested {reason} -> assertBool "reason" (Text.isInfixOf "9 seconds" reason)
        other -> assertBool (show other) False
  , testCase "only a counterexample is passed on to the agent" $ do
      let countered =
            Activity.Countered {claim = "c", seconds = 1, output = ["COUNTEREXAMPLE: []"]}
      assertBool
        "countered"
        (maybe False (Text.isInfixOf "COUNTEREXAMPLE: []") (PropertyTest.briefing countered))
      assertBool
        "unrefuted"
        ( isNothing
            (PropertyTest.briefing Activity.Unrefuted {claim = "c", seconds = 1, output = []})
        )
  ]
