module Main (main) where

import AuthenticationTest qualified
import ChatTest qualified
import OperationTest qualified
import Test.Tasty (defaultMain, testGroup)
import VerificationTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "application"
      [ testGroup "authentication" AuthenticationTest.tests
      , testGroup "chat" ChatTest.tests
      , testGroup "operation" OperationTest.tests
      , testGroup "verification" VerificationTest.tests
      ]
