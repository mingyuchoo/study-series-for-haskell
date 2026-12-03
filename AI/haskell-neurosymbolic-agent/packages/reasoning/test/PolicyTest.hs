module PolicyTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Reasoning.Diagnostic (Diagnostic (..))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Policy qualified as Policy
import Reasoning.Report (Report (..))
import Reasoning.Verdict qualified as Verdict
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

diagnostic :: Diagnostic.Severity -> Text -> Diagnostic
diagnostic severity message = Diagnostic {severity, line = 2, column = 4, message}

failure :: Diagnostic
failure = diagnostic Diagnostic.Failure "omega could not prove the goal"

warning :: Diagnostic
warning = diagnostic Diagnostic.Warning "declaration uses `sorry`"

report :: [Diagnostic] -> Maybe [Text] -> Report
report diagnostics axioms = Report {diagnostics, axioms}

found :: Text -> [Text]
found = Policy.forbidden []

tests :: [TestTree]
tests =
  [ testCase "a clean proof with allowed axioms is verified" $
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Quot.sound"]}
        (Policy.judge (report [] (Just ["propext", "Quot.sound"])))
  , testCase "a proof without axioms is verified" $
      assertEqual "verdict" Verdict.Verified {axioms = []} (Policy.judge (report [] (Just [])))
  , testCase "warnings alone do not reject" $
      assertEqual
        "verdict"
        Verdict.Verified {axioms = []}
        (Policy.judge (report [warning] (Just [])))
  , testCase "errors reject before axioms are read" $
      assertEqual
        "verdict"
        (Verdict.Rejected (Verdict.Errors [failure]))
        (Policy.judge (report [warning, failure] (Just [])))
  , testCase "a missing axiom list is unconfirmed" $
      assertEqual
        "verdict"
        (Verdict.Rejected Verdict.Unconfirmed)
        (Policy.judge (report [] Nothing))
  , testCase "sorryAx is incomplete even without an error" $
      assertEqual
        "verdict"
        (Verdict.Rejected Verdict.Incomplete)
        (Policy.judge (report [warning] (Just ["propext", "sorryAx"])))
  , testCase "other axioms are foreign" $
      assertEqual
        "verdict"
        (Verdict.Rejected (Verdict.ForeignAxioms ["Lean.ofReduceBool", "cheat"]))
        (Policy.judge (report [] (Just ["propext", "Lean.ofReduceBool", "cheat"])))
  , testCase "screening keeps only errors" $
      assertEqual "errors" [failure] (Policy.screen (report [warning, failure] Nothing))
  , testCase "forbidden words match whole tokens" $ do
      assertEqual "plain" ["sorry"] (found "exact sorry")
      assertEqual "punctuated" ["sorry"] (found "(sorry)")
      assertEqual "qualified" ["sorry"] (found "exact sorry.elim")
      assertEqual "prefix of an identifier" [] (found "exact sorry_free h")
      assertEqual "suffix of an identifier" [] (found "exact my_sorry")
      assertEqual "inside an identifier" [] (found "exact Nat.partial_sum h")
  , testCase "forbidden words are reported once and sorted" $
      assertEqual
        "words"
        ["namespace", "sorry", "theorem"]
        (found "sorry\nnamespace X\ntheorem claim : True := trivial\nsorry")
  , testCase "commands and block comments are forbidden" $ do
      assertEqual "eval" ["#<command>"] (found "#eval 1")
      assertEqual "print" ["#<command>"] (found "simp\n#print axioms claim")
      assertEqual "array literal" [] (found "exact #[1, 2].size_pos")
      assertEqual "comment" ["/-"] (found "simp /- hidden")
  , testCase "extra marks are forbidden only when requested" $ do
      assertEqual "without" [] (found "True := trivial")
      assertEqual "with" [":="] (Policy.forbidden [":="] "True := trivial")
  , testCase "ordinary tactics are allowed" $
      assertEqual
        "words"
        []
        (found "intro n\ninduction n with\n| zero => rfl\n| succ k ih => omega")
  , testCase "examine rejects blank, oversized and control text" $ do
      assertEqual "blank" (Left Policy.Blank) (Policy.examine 8 [] " \n\t")
      assertEqual "oversized" (Left (Policy.Oversized 8)) (Policy.examine 8 [] "123456789")
      assertEqual "exact limit" (Right "12345678") (Policy.examine 8 [] "12345678")
      assertEqual "multibyte" (Left (Policy.Oversized 8)) (Policy.examine 8 [] "∀∀∀")
      assertEqual "control" (Left Policy.Unprintable) (Policy.examine 8 [] "a\NULb")
      assertEqual "forbidden" (Left (Policy.Forbidden ["sorry"])) (Policy.examine 8 [] "sorry")
  , testCase "examine removes carriage returns" $
      assertEqual "text" (Right "a\nb") (Policy.examine 8 [] "a\r\nb")
  , testCase "clip cuts on a character boundary" $ do
      assertEqual "short" "∀x" (Policy.clip 4 "∀x")
      assertEqual "cut" "∀" (Policy.clip 5 "∀∀")
      assertEqual "nothing fits" "" (Policy.clip 2 "∀∀")
  , testCase "feedback keeps the first diagnostics within the byte limit" $ do
      let many = replicate 20 (diagnostic Diagnostic.Failure (Text.replicate 1000 "∀"))
          text = Policy.feedback many
      assertBool "within the limit" (lengthWord8 text <= Policy.maxFeedbackBytes)
      assertEqual
        "diagnostic count"
        Policy.maxFeedbackDiagnostics
        (length (Text.lines (Policy.feedback (replicate 20 failure))))
  , testCase "feedback shows the position" $
      assertEqual
        "text"
        "line 2, column 4: omega could not prove the goal"
        (Policy.feedback [failure])
  , testCase "every rejection has an explanation" $ do
      assertEqual
        "errors"
        (Policy.feedback [failure])
        (Policy.explain (Verdict.Errors [failure]))
      assertBool
        "incomplete"
        ("sorryAx" `Text.isInfixOf` Policy.explain Verdict.Incomplete)
      assertBool
        "foreign"
        ("cheat" `Text.isInfixOf` Policy.explain (Verdict.ForeignAxioms ["cheat"]))
      assertBool "unconfirmed" (not (Text.null (Policy.explain Verdict.Unconfirmed)))
  ]
