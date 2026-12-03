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
  ]
