module AdmissionTest (tests) where

import Data.Either (isLeft)
import Data.Text qualified as Text
import Kernel.Error qualified as Error
import Reasoning.Claim qualified as Claim
import Reasoning.Policy qualified as Policy
import Reasoning.Proof qualified as Proof
import Reasoning.Statement qualified as Statement
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "a claim is trimmed" $
      assertEqual
        "claim"
        (Right "n + 0 = n")
        (Claim.toText <$> Claim.validate "  n + 0 = n \n")
  , testCase "a blank claim is invalid" $
      assertEqual
        "claim"
        (Left (Error.InvalidInput "Claim must contain nonempty text"))
        (Claim.validate " \n ")
  , testCase "a claim is limited in bytes" $ do
      assertBool
        "at the limit"
        (not (isLeft (Claim.validate (Text.replicate Policy.maxClaimBytes "a"))))
      assertBool
        "over the limit"
        (isLeft (Claim.validate (Text.replicate (Policy.maxClaimBytes + 1) "a")))
      assertBool
        "multibyte over the limit"
        (isLeft (Claim.validate (Text.replicate (Policy.maxClaimBytes `div` 2) "가")))
  , testCase "a statement is trimmed" $
      assertEqual
        "statement"
        (Right "∀ n : Nat, n + 0 = n")
        (Statement.toText <$> Statement.admit "\n  ∀ n : Nat, n + 0 = n  \n")
  , testCase "a statement cannot carry a proof or a comment" $ do
      assertBool "definition" (isLeft (Statement.admit "True := trivial"))
      assertBool "comment" (isLeft (Statement.admit "True -- hidden"))
      assertBool "keyword" (isLeft (Statement.admit "theorem claim : True"))
  , testCase "a statement is limited in bytes" $
      assertBool
        "over the limit"
        (isLeft (Statement.admit (Text.replicate (Policy.maxStatementBytes + 1) "a")))
  , testCase "a proof keeps its inner indentation" $
      assertEqual
        "proof"
        (Right "intro n\n  cases n with\n  | zero => rfl\n  | succ k => omega")
        ( Proof.toText
            <$> Proof.admit "\n\nintro n\n  cases n with\n  | zero => rfl\n  | succ k => omega\n\n"
        )
  , testCase "a proof may contain line comments and definitions by have" $
      assertBool
        "admitted"
        (not (isLeft (Proof.admit "have h : 1 = 1 := rfl -- obvious\nexact h")))
  , testCase "a proof cannot open declarations or run commands" $ do
      assertBool "sorry" (isLeft (Proof.admit "sorry"))
      assertBool "namespace" (isLeft (Proof.admit "trivial\nnamespace X"))
      assertBool "command" (isLeft (Proof.admit "trivial\n#eval 1"))
      assertBool "elaborator" (isLeft (Proof.admit "run_tac pure ()"))
      assertBool "block comment" (isLeft (Proof.admit "trivial /-"))
  , testCase "a rejection names the offending text" $
      assertEqual
        "reason"
        (Left "The Lean code block used text that is not allowed here: sorry")
        (Proof.admit "exact sorry")
  ]
