module Main (main) where

import AuthenticationTest qualified
import ChatTest qualified
import CheckProjectTest qualified
import CheckedTurnTest qualified
import OperationTest qualified
import PropertyTest qualified
import SettingsTest qualified
import Test.Tasty (defaultMain, testGroup)
import VerificationTest qualified
import WorkspaceTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "application"
      [ testGroup "authentication" AuthenticationTest.tests
      , testGroup "chat" ChatTest.tests
      , testGroup "checked turn" CheckedTurnTest.tests
      , testGroup "operation" OperationTest.tests
      , testGroup "verification" VerificationTest.tests
      , testGroup "project check" CheckProjectTest.tests
      , testGroup "property test" PropertyTest.tests
      , testGroup "settings" SettingsTest.tests
      , testGroup "workspace" WorkspaceTest.tests
      ]
