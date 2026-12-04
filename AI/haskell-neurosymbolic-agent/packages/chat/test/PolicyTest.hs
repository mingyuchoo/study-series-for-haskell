module PolicyTest (tests) where

import Chat.AntigravityMode qualified as AntigravityMode
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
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
  , testCase "Codex default is least privileged" $
      assertEqual
        "default"
        ("untrusted", "read-only")
        ( CodexPolicy.approvalToText CodexPolicy.default_.approval
        , CodexPolicy.sandboxToText CodexPolicy.default_.sandbox
        )
  , testCase "Antigravity modes keep the names the runtime uses" $ do
      assertEqual
        "names"
        ["default", "accept-edits", "auto", "plan"]
        (map AntigravityMode.toText AntigravityMode.all)
      for_ AntigravityMode.all $ \mode ->
        assertEqual
          (show mode)
          (Just mode)
          (AntigravityMode.ofText (AntigravityMode.toText mode))
      assertEqual "unknown" Nothing (AntigravityMode.ofText "acceptEdits")
  ]
