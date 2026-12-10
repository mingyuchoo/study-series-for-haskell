module PolicyTest (tests) where

import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.Prompt qualified as Prompt
import Data.Foldable (for_)
import Data.Text qualified as Text
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "Claude modes round trip" $ do
      for_ ClaudePermissionMode.all $ \mode -> do
        let name = ClaudePermissionMode.toText mode
        assertEqual (Text.unpack name) (Just mode) (ClaudePermissionMode.ofText name)
      assertEqual "unknown" Nothing (ClaudePermissionMode.ofText "yolo")
  , testCase "Codex policies round trip" $ do
      for_ CodexPolicy.approvals $ \approval -> do
        let name = CodexPolicy.approvalToText approval
        assertEqual (Text.unpack name) (Just approval) (CodexPolicy.approvalOfText name)
      for_ CodexPolicy.sandboxes $ \sandbox -> do
        let name = CodexPolicy.sandboxToText sandbox
        assertEqual (Text.unpack name) (Just sandbox) (CodexPolicy.sandboxOfText name)
      assertEqual "unknown" Nothing (CodexPolicy.sandboxOfText "all-files")
  , testCase "default policies match Claude auto and Codex workspace-write" $ do
      assertEqual
        "claude default"
        "auto"
        (ClaudePermissionMode.toText Prompt.defaultOptions.claudePermissionMode)
      assertEqual
        "codex default"
        ("on-request", "workspace-write")
        ( CodexPolicy.approvalToText CodexPolicy.default_.approval
        , CodexPolicy.sandboxToText CodexPolicy.default_.sandbox
        )
  ]
