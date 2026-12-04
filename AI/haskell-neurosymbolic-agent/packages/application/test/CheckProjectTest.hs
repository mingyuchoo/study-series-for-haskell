module CheckProjectTest (tests) where

import Application.Contexts.CheckProject qualified as CheckProject
import Application.Roles.Checker (Checker (Checker))
import Application.Roles.Checker qualified as Checker
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Chat.Interaction qualified as Interaction
import Data.IORef (modifyIORef', newIORef, readIORef)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.ProjectCheck (Run (Run))
import Reasoning.ProjectCheck qualified as ProjectCheck
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

play
  :: Either Error Run
  -> IO (Either Error VerificationActivity, [Event], [ProjectCheck.Command])
play result = do
  events <- newIORef []
  asked <- newIORef []
  let checker = Checker {run = \given -> result <$ modifyIORef' asked (given :)}
      operator =
        Operator
          { emit = \event -> modifyIORef' events (event :)
          , respond = const (pure Interaction.Deny)
          }
      command = either (error . show) id (ProjectCheck.admit "make test")
  outcome <- CheckProject.run checker operator command
  (,,) outcome . reverse <$> readIORef events <*> readIORef asked

running :: Event
running =
  Event.Verification Activity.Progress {stage = Activity.Testing, attempt = 1, limit = 1}

tests :: [TestTree]
tests =
  [ testCase "the verdict comes from the run, after a progress notice" $ do
      let passed = Activity.Passed {command = "make test", seconds = 2}
      (outcome, events, asked) <-
        play (Right Run {ending = ProjectCheck.Exited 0, seconds = 2, output = []})
      assertEqual "outcome" (Right passed) outcome
      assertEqual "events" [running, Event.Verification passed] events
      assertEqual "ran once" ["make test"] (map ProjectCheck.toText asked)
  , testCase "a failing run is a verdict, not an error" $ do
      let broken =
            Activity.Broken
              { command = "make test"
              , status = 1
              , seconds = 2
              , output = ["boom"]
              , sites = []
              }
      (outcome, events, _) <-
        play (Right Run {ending = ProjectCheck.Exited 1, seconds = 2, output = ["boom"]})
      assertEqual "outcome" (Right broken) outcome
      assertEqual "events" [running, Event.Verification broken] events
  , testCase "a command that could not run gives no verdict" $ do
      (outcome, events, _) <- play (Left (Error.InvalidInput "missing"))
      assertEqual "outcome" (Left (Error.InvalidInput "missing")) outcome
      assertEqual "events" [running] events
  ]
