module LoginPolicyTest (tests) where

import Data.Either (isLeft)
import Identity.LoginPolicy qualified as LoginPolicy
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "device code is Codex only" $ do
      assertEqual "codex" (Right ()) (LoginPolicy.validate Provider.Codex True)
      assertEqual "claude browser" (Right ()) (LoginPolicy.validate Provider.Claude False)
      assertEqual
        "claude device"
        (Left (Error.InvalidInput "Device-code login is only supported by Codex"))
        (LoginPolicy.validate Provider.Claude True)
      assertEqual
        "antigravity browser"
        (Right ())
        (LoginPolicy.validate Provider.Antigravity False)
      assertBool "antigravity device" (isLeft (LoginPolicy.validate Provider.Antigravity True))
  ]
