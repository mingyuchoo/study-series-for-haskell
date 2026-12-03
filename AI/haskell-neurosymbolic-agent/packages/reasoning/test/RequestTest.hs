module RequestTest (tests) where

import Data.Either (fromRight)
import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.Draft qualified as Draft
import Reasoning.Library qualified as Library
import Reasoning.Request (Setback (..))
import Reasoning.Request qualified as Request
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

claim :: IO Claim
claim = either (const (assertFailure "invalid claim")) pure (Claim.validate "n + 0 = n")

statement :: IO Statement
statement =
  either
    (const (assertFailure "invalid statement"))
    pure
    (Statement.admit "∀ n : Nat, n + 0 = n")

contains :: Text -> Text -> Bool
contains = Text.isInfixOf

tests :: [TestTree]
tests =
  [ testCase "the first formalization request carries the claim only" $ do
      text <- (\claimed -> Request.formalize [] claimed Nothing) <$> claim
      assertBool "claim" (contains "n + 0 = n" text)
      assertBool "no rejection" (not (contains "rejected" text))
      assertBool "core only" (contains "Use core Lean 4 only" text)
  , testCase "requests name the imported modules instead of core Lean" $ do
      let libraries = fromRight [] (Library.parse "Mathlib Aesop")
      asked <- (\claimed -> Request.formalize libraries claimed Nothing) <$> claim
      wanted <- (\stated -> Request.prove libraries stated Nothing) <$> statement
      assertBool "statement request" (contains "already imported: Mathlib, Aesop." asked)
      assertBool "proof request" (contains "already imported: Mathlib, Aesop." wanted)
      assertBool "not core only" (not (contains "core Lean 4 only" (asked <> wanted)))
  , testCase "a formalization retry carries the objection" $ do
      text <-
        (\claimed -> Request.formalize [] claimed (Just "Unknown identifier `foo`")) <$> claim
      assertBool "objection" (contains "Unknown identifier `foo`" text)
  , testCase "the proof request quotes the statement as its only lean block" $ do
      text <- (\stated -> Request.prove [] stated Nothing) <$> statement
      assertEqual "block" (Just "∀ n : Nat, n + 0 = n") (Draft.extract text)
      assertBool "no rejection" (not (contains "rejected" text))
  , testCase "a proof retry carries the previous proof and the report" $ do
      text <-
        ( \stated ->
            Request.prove
              []
              stated
              ( Just
                  Setback
                    { attempted = Just (Draft.Affirmation, "omega")
                    , report = "line 2, column 2: failed"
                    }
              )
        )
          <$> statement
      assertEqual "previous proof" (Just "omega") (Draft.extract text)
      assertBool "report" (contains "line 2, column 2: failed" text)
  , testCase "the formalization request explains the definitions block" $ do
      asked <- (\claimed -> Request.formalize [] claimed Nothing) <$> claim
      assertBool "label" (contains "fenced code block labelled definitions" asked)
      assertBool "faithful" (contains "not about the original code" asked)
  , testCase "the proof request shows the definitions the proposition is about" $ do
      let defined = do
            given <- Definitions.admit "def double (n : Nat) : Nat := n + n"
            Statement.define given <$> Statement.admit "∀ n : Nat, double n = 2 * n"
      case defined of
        Right stated -> do
          let text = Request.prove [] stated Nothing
          assertBool "definitions" (contains "def double (n : Nat) : Nat := n + n" text)
          assertBool "fixed" (contains "cannot be changed" text)
          assertEqual
            "the proposition is still the last lean block"
            (Just "∀ n : Nat, double n = 2 * n")
            (Draft.extract text)
        Left reason -> assertFailure (Text.unpack reason)
  , testCase "both requests tell the agent not to use tools" $ do
      asked <- (\claimed -> Request.formalize [] claimed Nothing) <$> claim
      wanted <- (\stated -> Request.prove [] stated Nothing) <$> statement
      assertBool "statement request" (contains "Do not use tools or run commands." asked)
      assertBool "proof request" (contains "Do not use tools or run commands." wanted)
  , testCase "the proof request explains how to refute a false proposition" $ do
      text <- (\stated -> Request.prove [] stated Nothing) <$> statement
      assertBool "label" (contains "label the block refutation instead of lean" text)
      assertEqual
        "no refutation block yet"
        (Just (Draft.Affirmation, "∀ n : Nat, n + 0 = n"))
        (Draft.argument text)
  , testCase "a retry after a refutation shows it under its own label" $ do
      text <-
        ( \stated ->
            Request.prove
              []
              stated
              (Just Setback {attempted = Just (Draft.Refutation, "intro h"), report = "failed"})
        )
          <$> statement
      assertEqual
        "previous refutation"
        (Just (Draft.Refutation, "intro h"))
        (Draft.argument text)
  , testCase "a proof retry without an admitted proof carries only the report" $ do
      text <-
        ( \stated ->
            Request.prove [] stated (Just Setback {attempted = Nothing, report = "no block"})
        )
          <$> statement
      assertBool "no previous attempt" (not (contains "Previous attempt" text))
      assertBool "report" (contains "no block" text)
  ]
