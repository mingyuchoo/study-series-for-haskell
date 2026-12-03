module RequestTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Draft qualified as Draft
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
      text <- (`Request.formalize` Nothing) <$> claim
      assertBool "claim" (contains "n + 0 = n" text)
      assertBool "no rejection" (not (contains "rejected" text))
  , testCase "a formalization retry carries the objection" $ do
      text <- (`Request.formalize` Just "Unknown identifier `foo`") <$> claim
      assertBool "objection" (contains "Unknown identifier `foo`" text)
  , testCase "the proof request quotes the statement as its only lean block" $ do
      text <- (`Request.prove` Nothing) <$> statement
      assertEqual "block" (Just "∀ n : Nat, n + 0 = n") (Draft.extract text)
      assertBool "no rejection" (not (contains "rejected" text))
  , testCase "a proof retry carries the previous proof and the report" $ do
      text <-
        ( `Request.prove`
            Just Setback {attempted = Just "omega", report = "line 2, column 2: failed"}
        )
          <$> statement
      assertEqual "previous proof" (Just "omega") (Draft.extract text)
      assertBool "report" (contains "line 2, column 2: failed" text)
  , testCase "a proof retry without an admitted proof carries only the report" $ do
      text <-
        (`Request.prove` Just Setback {attempted = Nothing, report = "no block"}) <$> statement
      assertBool "no previous attempt" (not (contains "Previous attempt" text))
      assertBool "report" (contains "no block" text)
  ]
