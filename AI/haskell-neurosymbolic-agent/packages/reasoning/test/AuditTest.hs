module AuditTest (tests) where

import Data.Either (fromRight, isLeft)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Audit (Assertion (..))
import Reasoning.Audit qualified as Audit
import Reasoning.Diagnostic (Diagnostic (..))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library qualified as Library
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report (..))
import Reasoning.Statement qualified as Statement
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

claim :: Text -> Text -> [Text]
claim statement proof = ["```claim", statement, ":= by", proof, "```"]

reply :: [[Text]] -> Text
reply = Text.unlines . concat

tests :: [TestTree]
tests =
  [ testCase "claim blocks are split into a statement and a proof" $
      assertEqual
        "assertions"
        [ Assertion {statement = "∀ n : Nat,\n  n + 0 = n", proof = "intro n\nomega"}
        , Assertion {statement = "1 + 1 = 2", proof = "rfl"}
        ]
        ( Audit.assertions
            ( reply
                [ ["It holds."]
                , claim "∀ n : Nat,\n  n + 0 = n" "intro n\nomega"
                , ["```lean", "example : True := trivial", "```"]
                , ["``` Claim ", "1 + 1 = 2", "  := by  ", "rfl", "```"]
                ]
            )
        )
  , testCase "an answer without claim blocks has nothing to check" $ do
      assertEqual "plain" [] (Audit.assertions "The capital of France is Paris.")
      assertEqual
        "other blocks"
        []
        (Audit.assertions "```lean\nrfl\n```\n```python\nprint(1)\n```")
  , testCase "a claim block without the separator line is ignored" $
      assertEqual
        "assertions"
        []
        (Audit.assertions (reply [["```claim", "1 + 1 = 2", "rfl", "```"]]))
  , testCase "an unclosed claim block is ignored" $
      assertEqual "assertions" [] (Audit.assertions "```claim\n1 = 1\n:= by\nrfl")
  , testCase "at most the allowed number of claims is taken" $
      assertEqual
        "count"
        Audit.maxAssertions
        ( length
            (Audit.assertions (reply (replicate (Audit.maxAssertions + 2) (claim "1 = 1" "rfl"))))
        )
  , testCase "an admitted claim becomes a proof check of its statement" $
      case Audit.examine Assertion {statement = " 1 + 1 = 2 ", proof = "rfl"} of
        Right (shown, Inquiry.Holds statement proof) -> do
          assertEqual "shown" (Statement.toText statement) shown
          assertEqual "proof" "rfl" (Proof.toText proof)
        _ -> assertFailure "expected a proof check"
  , testCase "a claim with a forbidden word or a smuggled definition is not checked" $ do
      assertBool
        "sorry"
        (isLeft (Audit.examine Assertion {statement = "1 = 2", proof = "sorry"}))
      assertBool
        "definition in the statement"
        ( isLeft
            (Audit.examine Assertion {statement = "True := trivial\ntheorem x : 1 = 2", proof = "rfl"})
        )
      case Audit.examine Assertion {statement = "  1 = 2  ", proof = "sorry"} of
        Left Activity.Unchecked {statement} -> assertEqual "statement" "1 = 2" statement
        _ -> assertFailure "expected an unchecked finding"
  , testCase "a clean report with approved axioms is checked" $
      assertEqual
        "finding"
        Activity.Checked {statement = "1 + 1 = 2", axioms = ["propext"]}
        (Audit.finding "1 + 1 = 2" Report {diagnostics = [], axioms = Just ["propext"]})
  , testCase "errors, a placeholder or a missing axiom line are not checked" $ do
      let failed =
            Report
              { diagnostics =
                  [Diagnostic {severity = Diagnostic.Failure, line = 1, column = 0, message = "rfl failed"}]
              , axioms = Just ["sorryAx"]
              }
          unchecked = \case
            Activity.Unchecked {} -> True
            _ -> False
      assertBool "errors" (unchecked (Audit.finding "1 = 2" failed))
      assertBool
        "placeholder"
        (unchecked (Audit.finding "1 = 2" Report {diagnostics = [], axioms = Just ["sorryAx"]}))
      assertBool
        "no axiom line"
        (unchecked (Audit.finding "1 = 2" Report {diagnostics = [], axioms = Nothing}))
  , testCase "the follow-up question asks for blocks only or the word none" $ do
      let asked = Audit.inquiry []
      assertBool "blocks only" ("reply now with only such blocks" `Text.isInfixOf` asked)
      assertBool "none" ("reply with exactly: none" `Text.isInfixOf` asked)
      assertBool "no tools" ("Do not use tools or run commands" `Text.isInfixOf` asked)
      assertEqual "a reply of none has no claims" [] (Audit.assertions "none")
  , testCase "the instruction shows the block format and names what is imported" $ do
      let core = Audit.instruction []
          library = Audit.instruction (fromRight [] (Library.parse "Mathlib"))
      assertEqual
        "the example parses"
        [Assertion {statement = "∀ n : Nat, n + 0 = n", proof = "intro n\nomega"}]
        (Audit.assertions core)
      assertBool "core" ("core Lean 4 only" `Text.isInfixOf` core)
      assertBool "library" ("already imported: Mathlib." `Text.isInfixOf` library)
      assertBool "no tools" ("Do not run Lean yourself." `Text.isInfixOf` core)
  ]
