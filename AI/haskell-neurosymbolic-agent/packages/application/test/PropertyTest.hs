module PropertyTest (tests) where

import Application.Contexts.TestProperty qualified as TestProperty
import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Prober (Prober (Prober))
import Application.Roles.Prober qualified as Prober
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt qualified as Prompt
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim qualified as Claim
import Reasoning.ProjectCheck (Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.PropertyTest qualified as PropertyTest
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

data Result = Result
  { session :: Either Error (Maybe Text)
  , events :: [Text]
  , asked :: [Text]
  , requests :: [Interaction.Request]
  , programs :: [Text]
  }

display :: Event.Event -> [Text]
display = \case
  Event.Verification Activity.Progress {stage} -> [Text.pack (show stage)]
  Event.Verification Activity.Unrefuted {} -> ["unrefuted"]
  Event.Verification Activity.Countered {} -> ["countered"]
  Event.Verification Activity.Untested {reason} -> ["untested " <> reason]
  Event.Verification Activity.Abandoned {} -> ["abandoned"]
  _ -> []

play :: Either Error Text -> Interaction.Response -> Either Error Run -> IO Result
play reply answer finished = do
  events <- newIORef []
  asked <- newIORef []
  requests <- newIORef []
  programs <- newIORef []
  let agent =
        Agent
          { provider = Provider.Claude
          , prompt = \prompt _ -> do
              modifyIORef' asked (prompt.text :)
              pure ((\text -> Completion {sessionId = "s1", text}) <$> reply)
          }
      prober =
        Prober
          { run = \_ program ->
              finished <$ modifyIORef' programs (PropertyTest.programText program :)
          }
      operator =
        Operator
          { emit = \event -> modifyIORef' events (display event <>)
          , respond = \request -> answer <$ modifyIORef' requests (request :)
          }
      runner = either (error . show) id (PropertyTest.admitRunner "py python3")
      claim = either (error . show) id (Claim.validate "mean is bounded")
  outcome <-
    TestProperty.run
      agent
      prober
      operator
      (Conversation.start Nothing Provider.Claude Prompt.defaultOptions)
      runner
      claim
  Result (Conversation.sessionId <$> outcome) . reverse
    <$> readIORef events
    <*> readIORef asked
    <*> readIORef requests
    <*> readIORef programs

block :: Either Error Text
block = Right "Here.\n```property\nprint(1)\n```\n"

passed :: Either Error Run
passed = Right Run {ending = ProjectCheck.Exited 0, seconds = 1, output = ["tried 1000"]}

tests :: [TestTree]
tests =
  [ testCase "the test is written, confirmed, then run" $ do
      result <- play block Interaction.Allow passed
      assertEqual "session" (Right (Just "s1")) result.session
      assertEqual "events" ["Composing", "Reviewing", "Probing", "unrefuted"] result.events
      assertEqual "ran what was shown" ["print(1)\n"] result.programs
      assertEqual
        "shown"
        [ Interaction.PropertyApproval
            { claim = "mean is bounded"
            , invocation = "python3 haskell-agent-property.py"
            , program = "print(1)\n"
            }
        ]
        result.requests
      assertBool "asked for a test" (any (Text.isInfixOf "Claim: mean is bounded") result.asked)
  , testCase "a declined test is never run" $ do
      result <- play block Interaction.Deny passed
      assertEqual "events" ["Composing", "Reviewing", "abandoned"] result.events
      assertEqual "not run" [] result.programs
      assertEqual "session kept" (Right (Just "s1")) result.session
  , testCase "a counterexample is reported" $ do
      result <-
        play
          block
          Interaction.Allow
          (Right Run {ending = ProjectCheck.Exited 1, seconds = 1, output = ["COUNTEREXAMPLE: []"]})
      assertEqual "events" ["Composing", "Reviewing", "Probing", "countered"] result.events
  , testCase "a reply without a property block is not tested and asks nothing" $ do
      result <- play (Right "I cannot.") Interaction.Allow passed
      assertEqual
        "events"
        ["Composing", "untested " <> PropertyTest.missing]
        result.events
      assertEqual "no dialog" [] result.requests
      assertEqual "not run" [] result.programs
  , testCase "a test that could not be run is not tested" $ do
      result <- play block Interaction.Allow (Left (Error.InvalidInput "no python"))
      assertEqual
        "events"
        ["Composing", "Reviewing", "Probing", "untested no python"]
        result.events
      assertEqual "session kept" (Right (Just "s1")) result.session
  , testCase "a failed turn ends the operation" $ do
      result <- play (Left Error.TimedOut) Interaction.Allow passed
      assertEqual "outcome" (Left Error.TimedOut) result.session
      assertEqual "events" ["Composing"] result.events
  ]
