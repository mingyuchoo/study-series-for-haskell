module DefinitionsTest (tests) where

import Data.Either (isLeft, isRight)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Definitions qualified as Definitions
import Reasoning.Draft qualified as Draft
import Reasoning.Policy qualified as Policy
import Reasoning.Proof qualified as Proof
import Reasoning.Statement qualified as Statement
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

refused :: Text -> Bool
refused = isLeft . Definitions.admit

tests :: [TestTree]
tests =
  [ testCase "functions, structures and inductive types are admitted" $ do
      let source =
            Text.unlines
              [ ""
              , "inductive Tree where"
              , "  | leaf : Tree"
              , "  | node : Tree → Nat → Tree → Tree"
              , "  deriving Repr"
              , ""
              , "structure Point where"
              , "  x : Nat"
              , "  y : Nat"
              , ""
              , "def size : Tree → Nat"
              , "  | .leaf => 0"
              , "  | .node l _ r => size l + 1 + size r"
              , ""
              , "mutual"
              , "def isEven : Nat → Bool"
              , "  | 0 => true"
              , "  | n + 1 => isOdd n"
              , "def isOdd : Nat → Bool"
              , "  | 0 => false"
              , "  | n + 1 => isEven n"
              , "end"
              ]
      assertBool "admitted" (isRight (Definitions.admit source))
      assertEqual
        "leading blank lines are dropped"
        (Right "def f (n : Nat) : Nat := n")
        (Definitions.toText <$> Definitions.admit "\n\ndef f (n : Nat) : Nat := n\n\n")
  , testCase "what would weaken the proof is refused in definitions" $ do
      assertBool "sorry" (refused "def f : Nat := sorry")
      assertBool "axiom" (refused "axiom cheat : 1 = 2")
      assertBool "theorem" (refused "theorem cheat : 1 = 2 := rfl")
      assertBool "partial" (refused "partial def loop (n : Nat) : Nat := loop n")
      assertBool "unsafe" (refused "unsafe def f : Nat := 0")
      assertBool "implemented_by" (refused "@[implemented_by g] def f : Nat := 0")
      assertBool "opaque" (refused "opaque f : Nat → Nat")
      assertBool "notation" (refused "notation a \" + \" b => a")
      assertBool "import" (refused "import Mathlib")
      assertBool "command" (refused "#eval 1")
      assertBool "set_option" (refused "set_option autoImplicit true")
      assertBool "namespace" (refused "namespace N")
      assertBool "blank" (refused "  \n ")
      assertBool
        "too long"
        (refused ("def f : Nat := 0 -- " <> Text.replicate Policy.maxDefinitionsBytes "x"))
  , testCase "definitions stay forbidden in statements and proofs" $ do
      assertBool "statement" (isLeft (Statement.admit "def f : Nat := 0"))
      assertBool "proof" (isLeft (Proof.admit "def f : Nat := 0"))
  , testCase "a statement carries its definitions without showing them as its text" $ do
      let built = do
            given <- Definitions.admit "def double (n : Nat) : Nat := n + n"
            stated <- Statement.admit "∀ n : Nat, double n = 2 * n"
            pure (stated, Statement.define given stated)
      case built of
        Right (plain, defined) -> do
          assertEqual "plain" Nothing (Statement.definitions plain)
          assertEqual
            "defined"
            (Just "def double (n : Nat) : Nat := n + n")
            (Definitions.toText <$> Statement.definitions defined)
          assertEqual "text" "∀ n : Nat, double n = 2 * n" (Statement.toText defined)
          assertBool "they differ" (plain /= defined)
        Left reason -> assertBool (Text.unpack reason) False
  , testCase "the definitions block is found by its label" $ do
      let reply = "```definitions\ndef f : Nat := 0\n```\n```lean\nf = 0\n```"
      assertEqual "definitions" (Just "def f : Nat := 0") (Draft.definitions reply)
      assertEqual "statement" (Just "f = 0") (Draft.extract reply)
      assertEqual "absent" Nothing (Draft.definitions "```lean\n1 = 1\n```")
  ]
