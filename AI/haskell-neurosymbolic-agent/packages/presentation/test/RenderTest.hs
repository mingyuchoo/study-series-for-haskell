module RenderTest (tests) where

import Data.Text (Text)
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model (Model))
import Identity.Model qualified as Model
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Kernel.VerificationActivity qualified as Activity
import Presentation.Render qualified as Render
import Presentation.ToolNames qualified as ToolNames
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

status :: Maybe Text -> Maybe Text -> Bool -> AuthStatus
status account authMethod authenticated = AuthStatus {authenticated, account, authMethod}

activity :: Maybe Text -> ToolActivity.Status -> ToolActivity
activity name state = ToolActivity {id = "t1", name, status = state}

tests :: [TestTree]
tests =
  [ testCase "auth status lines" $ do
      assertEqual
        "signed in"
        "Claude: signed in as me@example.com (claude.ai)"
        (Render.authStatus Provider.Claude (status (Just "me@example.com") (Just "claude.ai") True))
      assertEqual
        "signed in anonymously"
        "ChatGPT / Codex: signed in"
        (Render.authStatus Provider.Codex (status Nothing Nothing True))
      assertEqual
        "signed out"
        "ChatGPT / Codex: signed out; use /login to sign in"
        (Render.authStatus Provider.Codex (status Nothing Nothing False))
  , testCase "authorization events" $ do
      assertEqual
        "browser"
        (Just "Open this link to sign in:\n  https://x")
        (Render.event Event.Authorization {url = "https://x", code = Nothing})
      assertEqual
        "device"
        (Just "Open this link and enter code ABCD:\n  https://x")
        (Render.event Event.Authorization {url = "https://x", code = Just "ABCD"})
      assertEqual "text is not an auth event" Nothing (Render.event (Event.Text "hi"))
  , testCase "model lines" $
      assertEqual
        "models"
        ["sonnet", "gpt-5\tGPT-5"]
        (Render.models [Model.ofAlias "sonnet", Model {id = "gpt-5", name = "GPT-5"}])
  , testCase "error line" $
      assertEqual
        "error"
        "error: The operation timed out; try again"
        (Render.failure Error.TimedOut)
  , testCase "tool line" $
      assertEqual
        "tool"
        "• Bash running"
        (Render.tool ToolActivity {id = "t", name = Just "Bash", status = ToolActivity.Running})
  , testCase "tool names are remembered by id" $ do
      let (names, _) = ToolNames.resolve ToolNames.empty (activity (Just "Bash") ToolActivity.Running)
          (_, resolved) = ToolNames.resolve names (activity Nothing ToolActivity.Completed)
      assertEqual "name" (Just "Bash") resolved.name
  , testCase "project check verdicts say who ran the command" $ do
      assertEqual
        "passed"
        "✔ Check passed · make test · 7s · run by the harness"
        (Render.verification Activity.Passed {command = "make test", seconds = 7})
      assertEqual
        "failed"
        "✘ Check failed · make test · exit status 2 · 7s · run by the harness\nboom\nbang"
        ( Render.verification
            Activity.Broken
              { command = "make test"
              , status = 2
              , seconds = 7
              , output = ["boom", "bang"]
              }
        )
      assertEqual
        "overran"
        "✘ Check did not finish · make test · stopped after 600s"
        (Render.verification Activity.Overran {command = "make test", seconds = 600})
      assertEqual
        "no counterexample"
        "✔ No counterexample found · mean is bounded · 2s · by the test you confirmed, not a proof\ntried 1000 inputs"
        ( Render.verification
            Activity.Unrefuted
              { claim = "mean is bounded"
              , seconds = 2
              , output = ["tried 1000 inputs"]
              }
        )
      assertEqual
        "counterexample"
        "✘ Counterexample · mean is bounded · 2s · run by the harness\nCOUNTEREXAMPLE: []"
        ( Render.verification
            Activity.Countered
              { claim = "mean is bounded"
              , seconds = 2
              , output = ["COUNTEREXAMPLE: []"]
              }
        )
      assertEqual
        "not tested"
        "✘ Not tested · mean is bounded\nbroken\nTraceback"
        ( Render.verification
            Activity.Untested {claim = "mean is bounded", reason = "broken", output = ["Traceback"]}
        )
      assertEqual
        "running"
        "Running the project check"
        ( Render.verification
            Activity.Progress {stage = Activity.Testing, attempt = 1, limit = 1}
        )
  ]
