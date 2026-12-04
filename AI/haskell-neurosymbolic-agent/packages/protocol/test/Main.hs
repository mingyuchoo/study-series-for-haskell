module Main (main) where

import AntigravityProtocolTest qualified
import AntigravityTurnTest qualified
import AuthorizationUrlTest qualified
import BubblewrapTest qualified
import ClaudeProtocolTest qualified
import ClaudeTurnTest qualified
import CodexProtocolTest qualified
import CodexTurnTest qualified
import ExecutablePathTest qualified
import HistoryLogTest qualified
import JsonLineTest qualified
import LeanProtocolTest qualified
import RuntimeEnvironmentTest qualified
import SystemPromptFileTest qualified
import Test.Tasty (defaultMain, testGroup)
import WorkPathTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "protocol"
      [ testGroup "json line" JsonLineTest.tests
      , testGroup "authorization url" AuthorizationUrlTest.tests
      , testGroup "runtime environment" RuntimeEnvironmentTest.tests
      , testGroup "claude" ClaudeProtocolTest.tests
      , testGroup "codex" CodexProtocolTest.tests
      , testGroup "claude turn machine" ClaudeTurnTest.tests
      , testGroup "codex turn machine" CodexTurnTest.tests
      , testGroup "antigravity" AntigravityProtocolTest.tests
      , testGroup "antigravity turn machine" AntigravityTurnTest.tests
      , testGroup "lean" LeanProtocolTest.tests
      , testGroup "bubblewrap" BubblewrapTest.tests
      , testGroup "executable path" ExecutablePathTest.tests
      , testGroup "history log" HistoryLogTest.tests
      , testGroup "system prompt file" SystemPromptFileTest.tests
      , testGroup "work path" WorkPathTest.tests
      ]
