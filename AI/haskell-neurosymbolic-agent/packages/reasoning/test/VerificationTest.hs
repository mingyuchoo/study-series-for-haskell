module VerificationTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.Diagnostic (Diagnostic (..))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report (..))
import Reasoning.Statement qualified as Statement
import Reasoning.Verification (Verification)
import Reasoning.Verification qualified as Verification
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

claim :: IO Claim
claim = either (const (assertFailure "invalid claim")) pure (Claim.validate "n + 0 = n")

fenced :: Text -> Text
fenced body = "```lean\n" <> body <> "\n```"

statementReply :: Verification.Signal
statementReply = Verification.Drafted (fenced "∀ n : Nat, n + 0 = n")

refutationReply :: Verification.Signal
refutationReply = Verification.Drafted "```refutation\nintro h\nomega\n```"

proofReply :: Verification.Signal
proofReply = Verification.Drafted (fenced "intro n\nomega")

clean :: Verification.Signal
clean = Verification.Checked Report {diagnostics = [], axioms = Nothing}

proved :: Verification.Signal
proved = Verification.Checked Report {diagnostics = [], axioms = Just ["propext"]}

broken :: Verification.Signal
broken =
  Verification.Checked
    Report
      { diagnostics =
          [ Diagnostic {severity = Diagnostic.Failure, line = 3, column = 2, message = "omega failed"}
          ]
      , axioms = Just ["sorryAx"]
      }

display :: Event -> Text
display = \case
  Event.Verification Activity.Progress {stage, attempt, limit} ->
    Text.pack (show stage <> " " <> show attempt <> "/" <> show limit)
  Event.Verification Activity.Verified {} -> "verified"
  Event.Verification Activity.Refuted {} -> "refuted"
  Event.Verification Activity.Unverified {} -> "unverified"
  Event.Verification Activity.Abandoned {} -> "abandoned"
  _ -> "other"

lastOf :: [a] -> Maybe a
lastOf = foldl' (const Just) Nothing

run :: [Verification.Signal] -> IO (Verification, [Text])
run signals = do
  (state, events) <- (`Verification.run` signals) <$> claim
  pure (state, map display events)

toConfirming :: [Verification.Signal]
toConfirming = [statementReply, clean]

toChecking :: [Verification.Signal]
toChecking = toConfirming <> [Verification.Approved, proofReply]

draftOf :: Verification -> IO Text
draftOf state = case Verification.need [] state of
  Verification.Draft text -> pure text
  _ -> assertFailure "expected a draft request"

tests :: [TestTree]
tests =
  [ testCase "a claim starts by asking for a statement" $ do
      (state, events) <- run []
      text <- draftOf state
      assertBool "request carries the claim" ("n + 0 = n" `Text.isInfixOf` text)
      assertEqual "events" ["Formalizing 1/2"] events
  , testCase "a statement is screened and then confirmed" $ do
      (screening, _) <- run [statementReply]
      case Verification.need [] screening of
        Verification.Check (Inquiry.WellFormed statement) ->
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
        _ -> assertFailure "expected a well-formedness check"
      (confirming, events) <- run toConfirming
      case Verification.need [] confirming of
        Verification.Confirm {claim = asked, statement} -> do
          assertEqual "claim" "n + 0 = n" (Claim.toText asked)
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
        _ -> assertFailure "expected a confirmation"
      assertEqual "events" ["Formalizing 1/2", "Screening 1/2", "Confirming 1/1"] events
  , testCase "a refutation is checked against the negation and concludes refuted" $ do
      let refuting = toConfirming <> [Verification.Approved, refutationReply]
      (checking, _) <- run refuting
      case Verification.need [] checking of
        Verification.Check (Inquiry.Fails statement proof) -> do
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
          assertEqual "proof" "intro h\nomega" (Proof.toText proof)
        _ -> assertFailure "expected a check of the negation"
      (state, events) <- run (refuting <> [proved])
      case Verification.outcome state of
        Just Verification.Refuted {axioms} -> assertEqual "axioms" ["propext"] axioms
        _ -> assertFailure "expected a refuted outcome"
      assertEqual "last event" (Just "refuted") (lastOf events)
  , testCase "a rejected refutation is retried and may be followed by a proof" $ do
      let refuting = toConfirming <> [Verification.Approved, refutationReply, broken]
      (retrying, _) <- run refuting
      text <- draftOf retrying
      assertBool
        "previous refutation"
        ("```refutation\nintro h\nomega\n```" `Text.isInfixOf` text)
      (state, _) <- run (refuting <> [proofReply, proved])
      case Verification.outcome state of
        Just Verification.Proved {} -> pure ()
        _ -> assertFailure "expected a proved outcome"
  , testCase "a refutation with a forbidden word is not checked" $ do
      (state, _) <-
        run
          (toConfirming <> [Verification.Approved, Verification.Drafted "```refutation\nsorry\n```"])
      case Verification.need [] state of
        Verification.Draft _ -> pure ()
        _ -> assertFailure "expected another draft request"
  , testCase "definitions travel with the statement to the check and the outcome" $ do
      let formalized =
            Verification.Drafted
              "```definitions\ndef double (n : Nat) : Nat := n + n\n```\n```lean\n∀ n : Nat, double n = 2 * n\n```"
          given statement = Definitions.toText <$> Statement.definitions statement
          source = Just "def double (n : Nat) : Nat := n + n"
      (screening, _) <- run [formalized]
      case Verification.need [] screening of
        Verification.Check (Inquiry.WellFormed statement) ->
          assertEqual "screened with definitions" source (given statement)
        _ -> assertFailure "expected a well-formedness check"
      (confirming, _) <- run [formalized, clean]
      case Verification.need [] confirming of
        Verification.Confirm {statement} -> assertEqual "confirmed with definitions" source (given statement)
        _ -> assertFailure "expected a confirmation"
      (state, events) <- run [formalized, clean, Verification.Approved, proofReply, proved]
      case Verification.outcome state of
        Just Verification.Proved {statement} -> assertEqual "proved with definitions" source (given statement)
        _ -> assertFailure "expected a proved outcome"
      assertEqual "last event" (Just "verified") (lastOf events)
  , testCase "definitions that the policy refuses send the claim back for another statement" $ do
      (state, events) <-
        run
          [ Verification.Drafted
              "```definitions\naxiom cheat : 1 = 2\n```\n```lean\n1 = 2\n```"
          ]
      text <- draftOf state
      assertBool "objection" ("axiom" `Text.isInfixOf` text)
      assertEqual "events" ["Formalizing 1/2", "Formalizing 2/2"] events
  , testCase "an approved statement is proved and checked" $ do
      (checking, _) <- run toChecking
      case Verification.need [] checking of
        Verification.Check (Inquiry.Holds statement proof) -> do
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
          assertEqual "proof" "intro n\nomega" (Proof.toText proof)
        _ -> assertFailure "expected a proof check"
      (state, events) <- run (toChecking <> [proved])
      case Verification.outcome state of
        Just Verification.Proved {axioms} -> assertEqual "axioms" ["propext"] axioms
        _ -> assertFailure "expected a proved outcome"
      assertEqual
        "events"
        [ "Formalizing 1/2"
        , "Screening 1/2"
        , "Confirming 1/1"
        , "Proving 1/3"
        , "Checking 1/3"
        , "verified"
        ]
        events
  , testCase "a declined statement is abandoned" $ do
      (state, events) <- run (toConfirming <> [Verification.Declined, proofReply, proved])
      case Verification.outcome state of
        Just (Verification.Abandoned statement) ->
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
        _ -> assertFailure "expected an abandoned outcome"
      assertEqual "last event" "abandoned" (last events)
  , testCase "proving cannot start without approval" $ do
      (state, _) <- run (toConfirming <> [proofReply, proved, clean])
      (expected, _) <- run toConfirming
      assertEqual "still confirming" expected state
      (early, _) <- run [Verification.Approved]
      (initial, _) <- run []
      assertEqual "approval before a statement is ignored" initial early
  , testCase "a statement that fails screening is retried with the diagnostics" $ do
      (state, events) <- run [statementReply, broken]
      text <- draftOf state
      assertBool "feedback" ("omega failed" `Text.isInfixOf` text)
      assertEqual "events" ["Formalizing 1/2", "Screening 1/2", "Formalizing 2/2"] events
  , testCase "formalization gives up after its attempts" $ do
      (state, events) <-
        run [Verification.Drafted "no code", Verification.Drafted (fenced "sorry")]
      case Verification.outcome state of
        Just Verification.Unverified {subject, reason} -> do
          assertEqual "no statement" Nothing subject
          assertBool "reason" ("sorry" `Text.isInfixOf` reason)
        _ -> assertFailure "expected an unverified outcome"
      assertEqual "events" ["Formalizing 1/2", "Formalizing 2/2", "unverified"] events
  , testCase "a rejected proof is retried with the proof and the report" $ do
      (state, events) <- run (toChecking <> [broken])
      text <- draftOf state
      assertBool "previous proof" ("intro n\nomega" `Text.isInfixOf` text)
      assertBool "report" ("line 3, column 2: omega failed" `Text.isInfixOf` text)
      assertEqual "last event" "Proving 2/3" (last events)
  , testCase "a proof draft that is not admitted spends an attempt without a check" $ do
      (state, events) <-
        run (toConfirming <> [Verification.Approved, Verification.Drafted (fenced "sorry")])
      text <- draftOf state
      assertBool "reason" ("not allowed" `Text.isInfixOf` text)
      assertEqual "last event" "Proving 2/3" (last events)
  , testCase "proving gives up after its attempts" $ do
      (state, events) <-
        run (toChecking <> [broken, proofReply, broken, proofReply, broken, proofReply, proved])
      case Verification.outcome state of
        Just Verification.Unverified {subject, reason} -> do
          assertEqual
            "statement"
            (Just "∀ n : Nat, n + 0 = n")
            (Statement.toText <$> subject)
          assertBool "reason" ("omega failed" `Text.isInfixOf` reason)
        _ -> assertFailure "expected an unverified outcome"
      assertEqual "checks" 3 (length (filter (Text.isPrefixOf "Checking") events))
      assertEqual "last event" "unverified" (last events)
  , testCase "a proof can succeed on a later attempt" $ do
      (state, _) <- run (toChecking <> [broken, proofReply, proved])
      case Verification.outcome state of
        Just Verification.Proved {} -> pure ()
        _ -> assertFailure "expected a proved outcome"
  , testCase "a missing axiom list never proves" $ do
      (state, _) <- run (toChecking <> [clean])
      assertEqual "not concluded" Nothing (Verification.outcome state)
  , testCase "a failure is final and silent" $ do
      (state, events) <- run (toChecking <> [Verification.Broke Error.TimedOut, proved])
      assertEqual
        "outcome"
        (Just (Verification.Failed Error.TimedOut))
        (Verification.outcome state)
      assertEqual "last event" "Checking 1/3" (last events)
  ]
