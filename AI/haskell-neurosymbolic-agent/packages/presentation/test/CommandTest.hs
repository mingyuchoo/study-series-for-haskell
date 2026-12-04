module CommandTest (tests) where

import Chat.AntigravityMode qualified as AntigravityMode
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider qualified as Provider
import Presentation.Command qualified as Command
import Presentation.Pane qualified as Pane
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

usage :: Text -> Text
usage input = case Command.parse input of
  Command.Invalid message -> message
  _ -> "not invalid"

isInvalid :: Command.Command -> Bool
isInvalid = \case
  Command.Invalid _ -> True
  _ -> False

tests :: [TestTree]
tests =
  [ testCase "usage lists the accepted values" $
      assertEqual
        "usage"
        [ "Usage: /provider claude|codex|antigravity"
        , "Usage: /approval untrusted|on-request|never"
        , "Usage: /sandbox read-only|workspace-write|danger-full-access"
        , "Usage: /mode default|accept-edits|auto|plan"
        , "Usage: /resume ID"
        , "Usage: /format markdown|org"
        ]
        (map usage ["/provider", "/approval", "/sandbox a b", "/mode", "/resume", "/format"])
  , testCase "help is grouped and complete" $ do
      assertEqual
        "sections"
        [ "Account"
        , "Provider and session"
        , "Model"
        , "Permissions"
        , "Verification"
        , "Terminal"
        , "General"
        ]
        (map (.title) Command.sections)
      for_ Command.sections $ \section -> do
        assertBool
          (Text.unpack section.title <> " heading")
          ((section.title <> ":") `elem` Command.help)
        for_ section.entries $ \entry -> do
          let name = Text.takeWhile (/= ' ') entry.syntax
          assertBool (Text.unpack entry.syntax) (("  " <> entry.syntax) `elem` Command.help)
          assertBool
            (Text.unpack name <> " is a known command")
            (not ("Unknown command" `Text.isPrefixOf` usage name))
  , testCase "input is parsed"
      $ for_
        [ ("  hello there ", Command.Send "hello there")
        , ("", Command.Skip)
        , ("   ", Command.Skip)
        , ("/exit", Command.Quit)
        , ("/quit", Command.Quit)
        , ("/help", Command.ShowHelp)
        , ("/prove  n + 0 = n ", Command.Prove "n + 0 = n")
        , ("/prove", Command.Invalid "Usage: /prove CLAIM")
        , ("/proof", Command.ShowProof)
        , ("/verify ask", Command.SetChecking Command.CheckAsked)
        , ("/verify on", Command.SetChecking Command.CheckStated)
        , ("/verify off", Command.SetChecking Command.NoChecking)
        , ("/verify", Command.Invalid "Usage: /verify ask|on|off")
        , ("/check", Command.RunCheck)
        , ("/runner py python3 -B", Command.SetRunner (Just "py python3 -B"))
        , ("/runner off", Command.SetRunner Nothing)
        , ("/runner py", Command.Invalid "Usage: /runner [EXT COMMAND|off]")
        , ("/property mean is  bounded", Command.Probe "mean is bounded")
        , ("/property", Command.Invalid "Usage: /property CLAIM")
        , ("/check off", Command.SetCheck Nothing)
        , ("/check cabal  test all", Command.SetCheck (Just "cabal test all"))
        , ("/proof now", Command.Invalid "Usage: /proof")
        , ("/login", Command.Login {deviceCode = False})
        , ("/login device", Command.Login {deviceCode = True})
        , ("/logout", Command.Logout)
        , ("/status", Command.Status)
        , ("/models", Command.Models)
        , ("/new", Command.NewSession)
        , ("/cd", Command.ChangeDirectory Nothing)
        , ("!cabal build all", Command.Shell "cabal build all")
        , ("!  ls -la /tmp ", Command.Shell "ls -la /tmp")
        , ("/shell", Command.OpenShell)
        , ("/pane", Command.TogglePane)
        , ("/pane auto", Command.SetPaneOpening Pane.Automatic)
        , ("/pane off", Command.SetPaneOpening Pane.Manual)
        , ("/cd  ../my project ", Command.ChangeDirectory (Just "../my project"))
        , ("/resume abc", Command.Resume "abc")
        , ("/model", Command.SetModel Nothing)
        , ("/model  opus ", Command.SetModel (Just "opus"))
        , ("/provider chatgpt", Command.SwitchProvider Provider.Codex)
        , ("/provider antigravity", Command.SwitchProvider Provider.Antigravity)
        , ("/format org", Command.SetFormat ReplyFormat.Org)
        , ("/permission plan", Command.SetPermissionMode ClaudePermissionMode.Plan)
        , ("/mode accept-edits", Command.SetMode AntigravityMode.AcceptEdits)
        , ("/mode default", Command.SetMode AntigravityMode.Default)
        , ("/approval never", Command.SetApproval CodexPolicy.Never)
        , ("/sandbox workspace-write", Command.SetSandbox CodexPolicy.WorkspaceWrite)
        ]
      $ \(input, expected) -> assertEqual (Text.unpack input) expected (Command.parse input)
  , testCase "mistakes are invalid"
      $ for_
        [ "/model a b"
        , "/unknown x"
        , "/provider gemini"
        , "/sandbox open"
        , "/login now"
        , "/resume"
        , "/format html"
        ]
      $ \input -> assertBool (Text.unpack input) (isInvalid (Command.parse input))
  ]
