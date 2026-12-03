module ExecutableTest (tests) where

import Infrastructure.Executable qualified as Executable
import Kernel.Error qualified as Error
import Support qualified
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

candidates :: Maybe String -> String -> [FilePath]
candidates searchPath = Executable.candidates searchPath "/work"

tests :: [TestTree]
tests =
  [ testCase "names are searched in absolute PATH entries" $
      assertEqual
        "path"
        ["/usr/bin/claude", "/opt/bin/claude"]
        (candidates (Just "/usr/bin::relative:/opt/bin") "claude")
  , testCase "paths are not searched" $ do
      assertEqual
        "relative"
        ["/work/./bin/claude"]
        (candidates (Just "/usr/bin") "./bin/claude")
      assertEqual "absolute" ["/opt/claude"] (candidates Nothing "/opt/claude")
  , testCase "empty name has no candidates" $
      assertEqual "empty" [] (candidates (Just "/usr/bin") "")
  , testCase "PATH is read from environment" $
      assertEqual
        "path"
        (Just "/bin:/usr/bin")
        (Executable.pathVariable [("HOME", "/h"), ("PATH", "/bin:/usr/bin")])
  , testCase "missing runtime is reported" $ do
      resolved <- Executable.resolve [("PATH", "/usr/bin:/bin")] "haskell-agent-missing-runtime"
      Support.checkError
        "missing"
        (Error.RuntimeNotFound "haskell-agent-missing-runtime")
        resolved
  ]
