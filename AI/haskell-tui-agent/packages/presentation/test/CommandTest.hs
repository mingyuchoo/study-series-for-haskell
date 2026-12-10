module CommandTest (tests) where

import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider qualified as Provider
import Presentation.Command qualified as Command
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
        , "Usage: /permission default|acceptEdits|plan|auto|dontAsk|bypassPermissions"
        , "Usage: /approval untrusted|on-request|never"
        , "Usage: /sandbox read-only|workspace-write|danger-full-access"
        , "Usage: /resume ID"
        , "Usage: /format markdown|org"
        ]
        (map usage ["/provider", "/permission", "/approval", "/sandbox a b", "/resume", "/format"])
  , testCase "help is grouped and complete" $ do
      assertEqual
        "sections"
        ["Account", "Provider and session", "Model", "Permissions", "General"]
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
        , ("/login", Command.Login {deviceCode = False})
        , ("/login device", Command.Login {deviceCode = True})
        , ("/logout", Command.Logout)
        , ("/status", Command.Status)
        , ("/models", Command.Models)
        , ("/new", Command.NewSession)
        , ("/clear", Command.Clear)
        , ("/sessions", Command.ListSessions)
        , ("/history", Command.ShowHistory Nothing)
        , ("/history haskell fold", Command.ShowHistory (Just "haskell fold"))
        , ("/resume abc", Command.Resume "abc")
        , ("/model", Command.SetModel Nothing)
        , ("/model  opus ", Command.SetModel (Just "opus"))
        , ("/provider chatgpt", Command.SwitchProvider Provider.Codex)
        , ("/provider antigravity", Command.SwitchProvider Provider.Antigravity)
        , ("/format org", Command.SetFormat ReplyFormat.Org)
        , ("/raw", Command.ToggleRaw)
        , ("/tools", Command.ToggleTools)
        , ("/permission plan", Command.SetPermissionMode ClaudePermissionMode.Plan)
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
        , "/raw on"
        , "/tools on"
        , "/permission-mode plan"
        , "/clear extra"
        , "/sessions extra"
        ]
      $ \input -> assertBool (Text.unpack input) (isInvalid (Command.parse input))
  ]
