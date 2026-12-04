module SettingsTest (tests) where

import Application.Contexts.KeepHistory qualified as KeepHistory
import Application.Settings (Settings)
import Application.Settings qualified as Settings
import Data.Either (isLeft)
import Data.Maybe (isNothing)
import Kernel.Provider qualified as Provider
import Reasoning.Library qualified as Library
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

parsed :: [String] -> [(String, String)] -> IO Settings
parsed arguments environment =
  maybe (assertFailure "refused") pure (Settings.parse arguments (`lookup` environment))

refused :: [String] -> Bool
refused arguments = isNothing (Settings.parse arguments (const Nothing))

tests :: [TestTree]
tests =
  [ testCase "nothing configured gives the defaults" $ do
      settings <- parsed [] []
      assertEqual "directory" Nothing settings.directory
      assertEqual "home" Nothing settings.home
      assertEqual "claude" "claude" (Settings.executable settings Provider.Claude)
      assertEqual "codex" "codex" (Settings.executable settings Provider.Codex)
      assertEqual "antigravity" "agy" (Settings.executable settings Provider.Antigravity)
      assertEqual "workers" Nothing settings.workers
      assertEqual "check timeout" Nothing settings.checkTimeout
      assertEqual "history" KeepHistory.Kept settings.history
      assertEqual "sandbox" Settings.Sandboxed settings.sandbox
      assertEqual "lean" "lean" settings.leanExecutable
      assertEqual "shell" "/bin/sh" settings.shell
      assertEqual "project" (Right Nothing) settings.leanProject
  , testCase "the argument wins over the variable for the directory" $ do
      configured <- parsed [] [("HASKELL_AGENT_WORKDIR", "/from/variable")]
      argued <- parsed ["/from/argument"] [("HASKELL_AGENT_WORKDIR", "/from/variable")]
      empty <- parsed [] [("HASKELL_AGENT_WORKDIR", "")]
      assertEqual "variable" (Just "/from/variable") configured.directory
      assertEqual "argument" (Just "/from/argument") argued.directory
      assertEqual "empty variable" Nothing empty.directory
  , testCase "the profile root is read from its variable" $ do
      settings <- parsed [] [("HASKELL_AGENT_HOME", "/profiles")]
      assertEqual "home" (Just "/profiles") settings.home
  , testCase "the interactive shell is the user's own" $ do
      settings <- parsed [] [("SHELL", "/usr/bin/fish")]
      empty <- parsed [] [("SHELL", "")]
      assertEqual "chosen" "/usr/bin/fish" settings.shell
      assertEqual "empty" "/bin/sh" empty.shell
  , testCase "options, empty and extra arguments are refused" $ do
      assertBool "option" (refused ["--help"])
      assertBool "empty" (refused [""])
      assertBool "two" (refused ["one", "two"])
  , testCase "each provider reads its own executable variable" $ do
      settings <-
        parsed
          []
          [ ("HASKELL_AGENT_CODEX_EXECUTABLE", "/opt/codex")
          , ("HASKELL_AGENT_CLAUDE_EXECUTABLE", "")
          ]
      assertEqual "codex" "/opt/codex" (Settings.executable settings Provider.Codex)
      assertEqual "empty falls back" "claude" (Settings.executable settings Provider.Claude)
  , testCase "numbers out of range fall back to the defaults" $ do
      valid <-
        parsed [] [("HASKELL_AGENT_DOMAINS", "0"), ("HASKELL_AGENT_CHECK_TIMEOUT", "1.5")]
      invalid <-
        parsed [] [("HASKELL_AGENT_DOMAINS", "-1"), ("HASKELL_AGENT_CHECK_TIMEOUT", "0")]
      unread <-
        parsed [] [("HASKELL_AGENT_DOMAINS", "many"), ("HASKELL_AGENT_CHECK_TIMEOUT", "soon")]
      assertEqual "workers" (Just 0) valid.workers
      assertEqual "timeout" (Just 1.5) valid.checkTimeout
      assertEqual "negative workers" Nothing invalid.workers
      assertEqual "zero timeout" Nothing invalid.checkTimeout
      assertEqual "unreadable workers" Nothing unread.workers
      assertEqual "unreadable timeout" Nothing unread.checkTimeout
  , testCase "history is only turned off by off" $ do
      off <- parsed [] [("HASKELL_AGENT_HISTORY", "off")]
      other <- parsed [] [("HASKELL_AGENT_HISTORY", "no")]
      assertEqual "off" KeepHistory.Forgotten off.history
      assertEqual "other" KeepHistory.Kept other.history
  , testCase "a Lean project imports Mathlib unless told otherwise" $ do
      standard <- parsed [] [("HASKELL_AGENT_LEAN_PROJECT", "/lake")]
      chosen <-
        parsed
          []
          [("HASKELL_AGENT_LEAN_PROJECT", "/lake"), ("HASKELL_AGENT_LEAN_IMPORTS", "Std, Aesop")]
      alone <- parsed [] [("HASKELL_AGENT_LEAN_IMPORTS", "not a module!")]
      let names = fmap (fmap (\project -> (project.directory, map Library.toText project.imports)))
      assertEqual "default" (Right (Just ("/lake", ["Mathlib"]))) (names standard.leanProject)
      assertEqual "chosen" (Right (Just ("/lake", ["Std", "Aesop"]))) (names chosen.leanProject)
      assertEqual "imports without a project" (Right Nothing) alone.leanProject
  , testCase "bad Lean imports are kept as an error for the first check" $ do
      settings <-
        parsed
          []
          [("HASKELL_AGENT_LEAN_PROJECT", "/lake"), ("HASKELL_AGENT_LEAN_IMPORTS", "1bad")]
      assertBool "error" (isLeft settings.leanProject)
  , testCase "the sandbox is only turned off by off" $ do
      off <- parsed [] [("HASKELL_AGENT_SANDBOX", "off")]
      other <- parsed [] [("HASKELL_AGENT_SANDBOX", "0")]
      assertEqual "off" Settings.Unsandboxed off.sandbox
      assertEqual "other" Settings.Sandboxed other.sandbox
  ]
