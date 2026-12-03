module LeanCheckTest (tests) where

import Application.Roles.Verifier qualified as Verifier
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Clock (diffUTCTime, getCurrentTime)
import GHC.Stack (HasCallStack)
import Infrastructure.LeanCheck (LeanCheck)
import Infrastructure.LeanCheck qualified as LeanCheck
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Policy qualified as Policy
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report)
import Reasoning.Report qualified as Report
import Reasoning.Statement qualified as Statement
import Reasoning.Verdict qualified as Verdict
import Support qualified
import System.Environment (setEnv)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

settings :: String -> IO LeanCheck.Settings
settings name = do
  executable <- Support.fakeRuntime
  root <- Support.freshRoot name
  pure
    LeanCheck.Settings
      { executable
      , sandbox = Nothing
      , root
      , timeout = 5
      , memoryMegabytes = 256
      }

prepared :: String -> IO LeanCheck
prepared name = settings name >>= fmap Support.ok . LeanCheck.prepare

admitted :: (HasCallStack) => Either Text a -> a
admitted = either (error . Text.unpack) id

holds :: (HasCallStack) => Text -> Inquiry
holds body =
  Inquiry.Holds (admitted (Statement.admit "True")) (admitted (Proof.admit body))

check :: LeanCheck -> Inquiry -> IO (Either Error Report)
check lean = (LeanCheck.verifier lean).check

tests :: [TestTree]
tests =
  [ testCase "a proof check returns the axioms from the announced line" $ do
      lean <- prepared "lean-proved"
      result <- Support.ok <$> check lean (holds "trivial")
      assertEqual "verdict" Verdict.Verified {axioms = ["propext"]} (Policy.judge result)
  , testCase "a statement check has no axioms and no errors" $ do
      lean <- prepared "lean-screened"
      result <-
        Support.ok <$> check lean (Inquiry.WellFormed (admitted (Statement.admit "True")))
      assertEqual "errors" [] (Policy.screen result)
      assertEqual "axioms" Nothing result.axioms
  , testCase "exit status 1 with diagnostics is a report, not a failure" $ do
      lean <- prepared "lean-error"
      result <- Support.ok <$> check lean (holds "trivial\nfake_error")
      assertEqual
        "positions"
        [(Diagnostic.Failure, 2, 0)]
        [(found.severity, found.line, found.column) | found <- result.diagnostics]
      assertEqual "verdict" 1 (length (Report.failures result))
  , testCase "another exit status is a verifier failure" $ do
      lean <- prepared "lean-crash"
      result <- check lean (holds "fake_crash")
      Support.checkError "crash" (Error.VerifierFailed "Lean exited with status 3") result
  , testCase "output that is not a message is a verifier failure" $ do
      lean <- prepared "lean-garbage"
      result <- check lean (holds "fake_garbage")
      Support.checkError
        "garbage"
        (Error.VerifierFailed "Lean printed a line that is not a message")
        result
  , testCase "a check that does not finish is reported as a rejection in time" $ do
      base <- settings "lean-hang"
      lean <- Support.ok <$> LeanCheck.prepare base {LeanCheck.timeout = 0.3}
      started <- getCurrentTime
      result <- Support.ok <$> check lean (holds "fake_hang")
      finished <- getCurrentTime
      assertBool "prompt" (diffUTCTime finished started < 5)
      assertEqual "axioms" Nothing result.axioms
      assertEqual "failures" 1 (length (Report.failures result))
  , testCase "the environment is reduced before lean starts" $ do
      setEnv "ANTHROPIC_API_KEY" "secret"
      lean <- prepared "lean-environment"
      result <- Support.ok <$> check lean (holds "fake_environment")
      assertEqual
        "environment"
        ["secret=none home=set"]
        (map (.message) result.diagnostics)
  , testCase "a missing lean is reported as a missing verifier" $ do
      base <- settings "lean-missing"
      result <- LeanCheck.prepare base {LeanCheck.executable = "./missing-lean.exe"}
      Support.checkError
        "missing"
        (Error.VerifierNotFound "./missing-lean.exe")
        (LeanCheck.isolation <$> result)
  , testCase "a missing sandbox falls back to unconfined checks" $ do
      base <- settings "lean-unconfined"
      lean <-
        Support.ok <$> LeanCheck.prepare base {LeanCheck.sandbox = Just "./missing-bwrap.exe"}
      assertEqual
        "isolation"
        (LeanCheck.Unconfined "./missing-bwrap.exe was not found")
        (LeanCheck.isolation lean)
      result <- Support.ok <$> check lean (holds "trivial")
      assertEqual "verdict" Verdict.Verified {axioms = ["propext"]} (Policy.judge result)
  , testCase "sandboxing that is turned off is reported" $ do
      lean <- prepared "lean-off"
      assertEqual
        "isolation"
        (LeanCheck.Unconfined "sandboxing is turned off")
        (LeanCheck.isolation lean)
  ]
