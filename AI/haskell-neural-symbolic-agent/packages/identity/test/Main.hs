module Main (main) where

import LoginPolicyTest qualified
import SignInTest qualified
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
  defaultMain $
    testGroup
      "identity"
      [ testGroup "login policy" LoginPolicyTest.tests
      , testGroup "sign in" SignInTest.tests
      ]
