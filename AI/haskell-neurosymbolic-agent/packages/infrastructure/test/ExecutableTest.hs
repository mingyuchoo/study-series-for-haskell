module ExecutableTest (tests) where

import Infrastructure.Executable qualified as Executable
import Kernel.Error qualified as Error
import Support qualified
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase)

tests :: [TestTree]
tests =
  [ testCase "missing runtime is reported" $ do
      resolved <- Executable.resolve [("PATH", "/usr/bin:/bin")] "haskell-agent-missing-runtime"
      Support.checkError
        "missing"
        (Error.RuntimeNotFound "haskell-agent-missing-runtime")
        resolved
  ]
