module RenderTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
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
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

status :: Maybe Text -> Maybe Text -> Bool -> AuthStatus
status account authMethod authenticated = AuthStatus {authenticated, account, authMethod}

activity :: Maybe Text -> ToolActivity.Status -> ToolActivity
activity name state =
  ToolActivity
    { id = "t1"
    , name
    , status = state
    , effect = Nothing
    , subject = Nothing
    , command = Nothing
    , output = Nothing
    , exit = Nothing
    }

tests :: [TestTree]
tests =
  [ testCase "a long directory keeps its end" $ do
      assertEqual "short" "/work/demo" (Render.directory 20 "/work/demo")
      assertEqual "long" "…ects/demo" (Render.directory 10 "/home/me/projects/demo")
  , testCase "auth status lines" $ do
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
        "Bash running"
        (Render.tool (activity (Just "Bash") ToolActivity.Running))
  , testCase "a tool line says what the tool acts on" $ do
      let acting name subject =
            (activity (Just name) ToolActivity.Completed) {ToolActivity.subject = Just subject}
      assertEqual
        "command"
        "Bash completed · cabal test all"
        (Render.tool (acting "Bash" "cabal  test\n  all"))
      assertEqual "already in the name" "ls completed" (Render.tool (acting "ls" "ls"))
      assertEqual
        "cut short"
        80
        ( Text.length (Render.tool (acting "x" (Text.replicate 200 "a")))
            - Text.length "x completed · "
        )
      assertEqual
        "an edited file is not repeated"
        "Edit completed · src/A.hs"
        ( Render.tool
            (acting "Edit" "src/A.hs") {ToolActivity.effect = Just (ToolActivity.Edits ["src/A.hs"])}
        )
  , testCase "what a tool acts on is remembered by id" $ do
      let named =
            (activity (Just "Bash") ToolActivity.Running) {ToolActivity.subject = Just "ls"}
          (names, _) = ToolNames.resolve ToolNames.empty named
          (_, resolved) = ToolNames.resolve names (activity Nothing ToolActivity.Completed)
      assertEqual "kept" "Bash completed · ls" (Render.tool resolved)
  , testCase "tool names are remembered by id" $ do
      let (names, _) = ToolNames.resolve ToolNames.empty (activity (Just "Bash") ToolActivity.Running)
          (_, resolved) = ToolNames.resolve names (activity Nothing ToolActivity.Completed)
      assertEqual "name" (Just "Bash") resolved.name
  , testCase "what a tool does to files is remembered by id" $ do
      let editing paths state =
            (activity (Just "Edit") state) {ToolActivity.effect = Just (ToolActivity.Edits paths)}
          (begun, _) = ToolNames.resolve ToolNames.empty (editing [] ToolActivity.Pending)
          (named, _) = ToolNames.resolve begun (editing ["a.py"] ToolActivity.Running)
          (again, _) = ToolNames.resolve named (editing [] ToolActivity.Running)
          (_, resolved) = ToolNames.resolve again (activity Nothing ToolActivity.Completed)
      assertEqual "paths" ["a.py"] (ToolActivity.edited resolved)
      assertBool "alters" (ToolActivity.alters resolved)
      assertBool
        "reading does not"
        ( not
            ( ToolActivity.alters
                (activity (Just "Read") ToolActivity.Completed)
                  { ToolActivity.effect = Just ToolActivity.Inspects
                  }
            )
        )
      assertBool "unknown may" (ToolActivity.alters (activity Nothing ToolActivity.Completed))
  , testCase "a tool line names the files it edits" $ do
      let editing name paths =
            (activity (Just name) ToolActivity.Completed)
              { ToolActivity.effect = Just (ToolActivity.Edits paths)
              }
      assertEqual
        "named"
        "Edit completed · a.py, b.py"
        (Render.tool (editing "Edit" ["a.py", "b.py"]))
      assertEqual
        "already in the title"
        "File a.py completed"
        (Render.tool (editing "File a.py" ["a.py"]))
      assertEqual
        "many"
        "a, b, c, d, e, f and 2 more"
        (Render.files ["a", "b", "c", "d", "e", "f", "g", "h"])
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
              , sites = ["a.hs:1"]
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
