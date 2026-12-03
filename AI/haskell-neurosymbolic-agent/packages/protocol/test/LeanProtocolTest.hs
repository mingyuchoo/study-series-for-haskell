module LeanProtocolTest (tests) where

import Data.Either (isLeft)
import Data.Text (Text)
import Data.Text qualified as Text
import Fixture qualified
import GHC.Stack (HasCallStack)
import Protocol.LeanProtocol (Source (..))
import Protocol.LeanProtocol qualified as Lean
import Reasoning.Definitions qualified as Definitions
import Reasoning.Diagnostic (Diagnostic (..))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Reasoning.Policy qualified as Policy
import Reasoning.Proof (Proof)
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report (..))
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Reasoning.Verdict qualified as Verdict
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

statement :: (HasCallStack) => Text -> Statement
statement = either (error . Text.unpack) id . Statement.admit

proof :: (HasCallStack) => Text -> Proof
proof = either (error . Text.unpack) id . Proof.admit

holds :: Text -> Text -> Source
holds stated body = Lean.assemble [] (Inquiry.Holds (statement stated) (proof body))

wellFormed :: Text -> Source
wellFormed = Lean.assemble [] . Inquiry.WellFormed . statement

defined :: (HasCallStack) => Text -> Text -> Statement
defined given stated =
  Statement.define
    (either (error . Text.unpack) id (Definitions.admit given))
    (statement stated)

libraries :: (HasCallStack) => Text -> [Library]
libraries = either (error . Text.unpack) id . Library.parse

recorded :: Int -> Source
recorded bodyLength =
  Source
    { text = ""
    , preludeLine = 1
    , preludeLength = 0
    , bodyLine = 4
    , bodyLength
    , indentation = 2
    , axiomsLine = Just (4 + bodyLength)
    }

replay :: Source -> FilePath -> IO Report
replay source name =
  Lean.report source . map (Fixture.ok . Lean.decode) <$> Fixture.messages name

information :: Int -> Text -> Diagnostic
information line message =
  Diagnostic {severity = Diagnostic.Information, line, column = 0, message}

positions :: Report -> [(Diagnostic.Severity, Int, Int)]
positions result =
  [ (diagnostic.severity, diagnostic.line, diagnostic.column)
  | diagnostic <- result.diagnostics
  ]

tests :: [TestTree]
tests =
  [ testCase "a statement check wraps the statement on its own lines" $ do
      let source = wellFormed "∀ n : Nat,\n  n + 0 = n"
      assertEqual "text" "#check ((\n∀ n : Nat,\n  n + 0 = n\n) : Prop)\n" source.text
      assertEqual "body" (2, 2, 0) (source.bodyLine, source.bodyLength, source.indentation)
      assertEqual "no axioms line" Nothing source.axiomsLine
  , testCase "a proof check states the theorem and asks for its axioms" $ do
      let source = holds "∀ n : Nat, n + 0 = n" "intro n\nomega"
      assertEqual
        "text"
        "theorem claim :\n  ∀ n : Nat, n + 0 = n\n  := by\n  intro n\n  omega\n#print axioms _root_.claim\n"
        source.text
      assertEqual "metadata" (recorded 2) source {text = ""}
  , testCase "blank proof lines stay blank and inner indentation is kept" $ do
      let source = holds "True ∧\n  True" "constructor\n\n· trivial\n· cases 1 with\n  | _ => trivial"
      assertEqual
        "text"
        ( Text.unlines
            [ "theorem claim :"
            , "  True ∧"
            , "    True"
            , "  := by"
            , "  constructor"
            , ""
            , "  · trivial"
            , "  · cases 1 with"
            , "    | _ => trivial"
            , "#print axioms _root_.claim"
            ]
        )
        source.text
      assertEqual "body line" 5 source.bodyLine
      assertEqual "axioms line" (Just 10) source.axiomsLine
  , testCase "imported modules come first and shift the recorded lines" $ do
      let imported = libraries "Mathlib Aesop"
          proving =
            Lean.assemble
              imported
              (Inquiry.Holds (statement "∀ x : ℝ, 0 ≤ x ^ 2") (proof "intro x\npositivity"))
          stating = Lean.assemble imported (Inquiry.WellFormed (statement "∀ x : ℝ, 0 ≤ x ^ 2"))
      assertEqual
        "proof text"
        ( Text.unlines
            [ "import Mathlib"
            , "import Aesop"
            , "theorem claim :"
            , "  ∀ x : ℝ, 0 ≤ x ^ 2"
            , "  := by"
            , "  intro x"
            , "  positivity"
            , "#print axioms _root_.claim"
            ]
        )
        proving.text
      assertEqual "proof lines" (6, Just 8) (proving.bodyLine, proving.axiomsLine)
      assertEqual
        "statement text"
        "import Mathlib\nimport Aesop\n#check ((\n∀ x : ℝ, 0 ≤ x ^ 2\n) : Prop)\n"
        stating.text
      assertEqual "statement line" 4 stating.bodyLine
      assertEqual "preamble" "import Mathlib\nimport Aesop\n" (Lean.preamble imported)
  , testCase "a recorded proof that uses an imported module is verified" $ do
      result <-
        replay
          ( Lean.assemble
              (libraries "Mathlib")
              (Inquiry.Holds (statement "∀ x : ℝ, 0 ≤ x ^ 2") (proof "intro x\npositivity"))
          )
          "lean-library-proved.jsonl"
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Classical.choice", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a recorded failure below an import is located in the proof" $ do
      result <-
        replay
          ( Lean.assemble
              (libraries "Mathlib")
              (Inquiry.Holds (statement "∀ x : ℝ, 0 ≤ x ^ 2") (proof "intro x\nomega"))
          )
          "lean-library-failed.jsonl"
      assertEqual "positions" [(Diagnostic.Failure, 2, 0)] (positions result)
      assertBool "rejected" (Policy.judge result /= Verdict.Verified {axioms = []})
  , testCase "built modules are looked for in the project and in each of its packages" $ do
      assertEqual
        "directories"
        [ "/p/.lake/packages/aesop/.lake/build/lib/lean"
        , "/p/.lake/packages/mathlib/.lake/build/lib/lean"
        , "/p/.lake/build/lib/lean"
        ]
        (Lean.libraryDirectories "/p" ["aesop", "mathlib"])
      assertEqual
        "search path"
        ("LEAN_PATH", "/a:/b")
        (Lean.searchPath ["/a", "/b"])
  , testCase "a refutation states the negation and keeps its line numbers" $ do
      let source =
            Lean.assemble
              (libraries "Mathlib")
              ( Inquiry.Fails
                  (statement "∀ n : Nat,\n  ∃ k : Nat, n = 2 * k")
                  (proof "intro h\nomega")
              )
      assertEqual
        "text"
        ( Text.unlines
            [ "import Mathlib"
            , "theorem claim :"
            , "  ¬ ("
            , "    ∀ n : Nat,"
            , "      ∃ k : Nat, n = 2 * k"
            , "  )"
            , "  := by"
            , "  intro h"
            , "  omega"
            , "#print axioms _root_.claim"
            ]
        )
        source.text
      assertEqual
        "lines"
        (8, 2, Just 10)
        (source.bodyLine, source.bodyLength, source.axiomsLine)
  , testCase "definitions sit between the imports and the theorem and shift the lines" $ do
      let stated = defined "def double (n : Nat) : Nat :=\n  n + n" "∀ n : Nat, double n = 2 * n"
          proving = Lean.assemble (libraries "Mathlib") (Inquiry.Holds stated (proof "intro n\nomega"))
          refuting = Lean.assemble [] (Inquiry.Fails stated (proof "intro h"))
          stating = Lean.assemble [] (Inquiry.WellFormed stated)
      assertEqual
        "proof text"
        ( Text.unlines
            [ "import Mathlib"
            , "def double (n : Nat) : Nat :="
            , "  n + n"
            , "theorem claim :"
            , "  ∀ n : Nat, double n = 2 * n"
            , "  := by"
            , "  intro n"
            , "  omega"
            , "#print axioms _root_.claim"
            ]
        )
        proving.text
      assertEqual
        "proof lines"
        (2, 2, 7, Just 9)
        (proving.preludeLine, proving.preludeLength, proving.bodyLine, proving.axiomsLine)
      assertEqual "refutation body" (8, Just 9) (refuting.bodyLine, refuting.axiomsLine)
      assertEqual
        "statement text"
        "def double (n : Nat) : Nat :=\n  n + n\n#check ((\n∀ n : Nat, double n = 2 * n\n) : Prop)\n"
        stating.text
      assertEqual
        "statement lines"
        (1, 2, 4)
        (stating.preludeLine, stating.preludeLength, stating.bodyLine)
  , testCase "an error inside the definitions is reported against their lines" $ do
      let stated = defined "def double (n : Nat) : Nat :=\n  n + missing" "∀ n : Nat, double n = 2 * n"
          source = Lean.assemble (libraries "Mathlib") (Inquiry.WellFormed stated)
          failure line column =
            Diagnostic {severity = Diagnostic.Failure, line, column, message = "unknown identifier"}
          result = Lean.report source [failure 3 6, failure 5 0, failure 1 0]
      assertEqual
        "diagnostics"
        [ Diagnostic
            { severity = Diagnostic.Failure
            , line = 2
            , column = 6
            , message = "in the definitions: unknown identifier"
            }
        , failure 1 0
        , failure 1 0
        ]
        result.diagnostics
  , testCase "lean reads the source from standard input with bounded resources" $
      assertEqual
        "arguments"
        ["--json", "--stdin", "--threads=1", "--memory=2048"]
        (Lean.arguments 2048)
  , testCase "only the search path, home and locale reach lean" $
      assertEqual
        "environment"
        [("PATH", "/usr/bin"), ("HOME", "/home/me"), ("LC_ALL", "C.UTF-8"), ("ELAN_HOME", "/e")]
        ( Lean.environment
            [ ("PATH", "/usr/bin")
            , ("ANTHROPIC_API_KEY", "secret")
            , ("HOME", "/home/me")
            , ("HTTPS_PROXY", "http://proxy")
            , ("LC_ALL", "C.UTF-8")
            , ("SSH_AUTH_SOCK", "/run/agent")
            , ("ELAN_HOME", "/e")
            ]
        )
  , testCase "an unfinished check is reported as a failure without axioms" $ do
      let result = Lean.unfinished 30
      assertEqual "axioms" Nothing result.axioms
      assertEqual "positions" [(Diagnostic.Failure, 1, 0)] (positions result)
      assertEqual "verdict" 1 (length (Policy.screen result))
  , testCase "messages decode by severity" $ do
      let decoded severity =
            (.severity)
              <$> Lean.decode
                ( Fixture.parse
                    ("{'severity':'" <> severity <> "','data':'m','pos':{'line':3,'column':2}}")
                )
      assertEqual "information" (Right Diagnostic.Information) (decoded "information")
      assertEqual "warning" (Right Diagnostic.Warning) (decoded "warning")
      assertEqual "error" (Right Diagnostic.Failure) (decoded "error")
      assertBool "unknown" (isLeft (decoded "fatal"))
  , testCase "messages without text or position are rejected" $ do
      assertBool
        "no text"
        (isLeft (Lean.decode (Fixture.parse "{'severity':'error','pos':{'line':1,'column':0}}")))
      assertBool
        "no position"
        (isLeft (Lean.decode (Fixture.parse "{'severity':'error','data':'m'}")))
  , testCase "the axiom announcement is parsed strictly" $ do
      assertEqual "none" (Just []) (Lean.axioms "'claim' does not depend on any axioms")
      assertEqual
        "some"
        (Just ["propext", "Quot.sound"])
        (Lean.axioms "'claim' depends on axioms: [propext, Quot.sound]")
      assertEqual
        "wrapped"
        (Just ["propext", "Classical.choice", "Quot.sound"])
        (Lean.axioms "'claim' depends on axioms: [propext,\n Classical.choice,\n Quot.sound]\n")
      assertEqual "other theorem" Nothing (Lean.axioms "'X.claim' depends on axioms: [propext]")
      assertEqual "unclosed" Nothing (Lean.axioms "'claim' depends on axioms: [propext")
      assertEqual "empty name" Nothing (Lean.axioms "'claim' depends on axioms: [propext, ]")
      assertEqual "other text" Nothing (Lean.axioms "∀ (n : Nat), n + 0 = n : Prop")
  , testCase "a recorded proof is verified" $ do
      result <- replay (holds "∀ n : Nat, n + 0 = n" "intro n\nomega") "lean-proved.jsonl"
      assertEqual
        "report"
        Report {diagnostics = [], axioms = Just ["propext", "Quot.sound"]}
        result
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a recorded proof with classical axioms is verified" $ do
      result <-
        replay
          (holds "∀ p q : Prop, p → q → p ∧ q" "intro p q hp hq\ngrind")
          "lean-classical.jsonl"
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Classical.choice", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a recorded tactic failure is located in the proof" $ do
      result <- replay (holds "∀ n : Nat, n + 1 = n" "intro n\nomega") "lean-failed.jsonl"
      assertEqual "positions" [(Diagnostic.Failure, 2, 0)] (positions result)
      assertEqual "axioms" (Just ["sorryAx"]) result.axioms
      case Policy.judge result of
        Verdict.Rejected (Verdict.Errors [failure]) ->
          assertBool "message" ("omega could not prove the goal" `Text.isPrefixOf` failure.message)
        other -> assertEqual "verdict" (Verdict.Rejected Verdict.Unconfirmed) other
  , testCase "a recorded unsolved goal outside the proof lines points at its start" $ do
      result <- replay (holds "∀ a b : Nat, a + b = b + a" "intro a b") "lean-unsolved.jsonl"
      assertEqual "positions" [(Diagnostic.Failure, 1, 0)] (positions result)
  , testCase "a recorded sorry exits cleanly but is incomplete" $ do
      result <- replay (recorded 1) "lean-sorry.jsonl"
      assertEqual "positions" [(Diagnostic.Warning, 1, 0)] (positions result)
      assertEqual "verdict" (Verdict.Rejected Verdict.Incomplete) (Policy.judge result)
  , testCase "a recorded shadowing theorem does not hide the claim" $ do
      result <- replay (recorded 3) "lean-shadow.jsonl"
      assertEqual "axioms" (Just ["sorryAx"]) result.axioms
      assertEqual "verdict" (Verdict.Rejected Verdict.Incomplete) (Policy.judge result)
  , testCase "a recorded well-formed statement passes screening" $ do
      result <- replay (wellFormed "∀ n : Nat, n + 0 = n") "lean-screened.jsonl"
      assertEqual "errors" [] (Policy.screen result)
      assertEqual "axioms" Nothing result.axioms
  , testCase "a recorded unknown identifier fails screening at its position" $ do
      result <- replay (wellFormed "∀ n : Nat, n + foo = n") "lean-unscreened.jsonl"
      assertEqual
        "errors"
        [ Diagnostic
            { severity = Diagnostic.Failure
            , line = 1
            , column = 15
            , message = "Unknown identifier `foo`"
            }
        ]
        (Policy.screen result)
  , testCase "a recorded statement with free variables fails screening" $ do
      result <- replay (wellFormed "n + 0 = n") "lean-free.jsonl"
      assertEqual "errors" 2 (length (Policy.screen result))
  , testCase "a recorded statement that is not a proposition fails screening" $ do
      result <- replay (wellFormed "Nat") "lean-nonprop.jsonl"
      assertEqual "positions" [(Diagnostic.Failure, 1, 0)] (positions result)
  , testCase "an announcement on another line is not read as the axioms" $ do
      let forged = information 5 "'claim' does not depend on any axioms"
          result = Lean.report (recorded 2) [forged]
      assertEqual "axioms" Nothing result.axioms
      assertEqual "verdict" (Verdict.Rejected Verdict.Unconfirmed) (Policy.judge result)
  , testCase "two announcements on the axioms line are not trusted" $ do
      let genuine = information 6 "'claim' depends on axioms: [sorryAx]"
          forged = information 6 "'claim' does not depend on any axioms"
      assertEqual "axioms" Nothing (Lean.report (recorded 2) [forged, genuine]).axioms
  , testCase "an error on the axioms line stays a diagnostic" $ do
      let failure =
            Diagnostic
              { severity = Diagnostic.Failure
              , line = 6
              , column = 14
              , message = "Unknown constant `claim`"
              }
          result = Lean.report (recorded 2) [failure]
      assertEqual "axioms" Nothing result.axioms
      assertEqual "positions" [(Diagnostic.Failure, 1, 0)] (positions result)
  ]
