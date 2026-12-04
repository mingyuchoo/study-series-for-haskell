module Main (main) where

import AccountTest qualified
import ChatTest qualified
import ExecutableTest qualified
import HistoryTest qualified
import LeanCheckTest qualified
import ParallelTest qualified
import ProcessTest qualified
import ProfileTest qualified
import ProjectCheckTest qualified
import PropertyRunTest qualified
import RpcTest qualified
import ShellTest qualified
import System.Environment (setEnv)
import SystemPromptTest qualified
import Test.Tasty (defaultMain, localOption, testGroup)
import Test.Tasty.Runners (NumThreads (NumThreads))
import WorkDirectoryTest qualified

main :: IO ()
main = do
  setEnv "HASKELL_AGENT_PASS_ENV" "FAKE_SCENARIO"
  defaultMain . localOption (NumThreads 1) $
    testGroup
      "infrastructure"
      [ testGroup "executable" ExecutableTest.tests
      , testGroup "profile" ProfileTest.tests
      , testGroup "system prompt" SystemPromptTest.tests
      , testGroup "history" HistoryTest.tests
      , testGroup "process" ProcessTest.tests
      , testGroup "rpc" RpcTest.tests
      , testGroup "account" AccountTest.tests
      , testGroup "chat" ChatTest.tests
      , testGroup "parallel" ParallelTest.tests
      , testGroup "lean check" LeanCheckTest.tests
      , testGroup "project check" ProjectCheckTest.tests
      , testGroup "property run" PropertyRunTest.tests
      , testGroup "work directory" WorkDirectoryTest.tests
      , testGroup "shell" ShellTest.tests
      ]
