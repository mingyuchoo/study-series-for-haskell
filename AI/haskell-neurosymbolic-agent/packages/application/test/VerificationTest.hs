module VerificationTest (tests) where

import Application.Contexts.VerifyClaim qualified as VerifyClaim
import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier (Verifier))
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Either (fromRight)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim qualified as Claim
import Reasoning.Diagnostic (Diagnostic (Diagnostic))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report (Report))
import Reasoning.Report qualified as Report
import Reasoning.Statement qualified as Statement
import Reasoning.Verification (Outcome)
import Reasoning.Verification qualified as Verification
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

data Stage = Stage
  { replies :: IORef [Either Error Text]
  , prompts :: IORef [Prompt]
  , reports :: IORef [Either Error Report]
  , inquiries :: IORef [Inquiry]
  , requests :: IORef [Interaction.Request]
  , events :: IORef [Event]
  , asking :: IORef [Interaction.Request]
  , answers :: IORef [Interaction.Response]
  }

data Result = Result
  { outcome :: Outcome
  , conversation :: Conversation
  , prompts :: [Prompt]
  , inquiries :: [Inquiry]
  , requests :: [Interaction.Request]
  , events :: [Text]
  , answers :: [Interaction.Response]
  }

next :: IORef [Either Error a] -> IO (Either Error a)
next script = atomicModifyIORef' script $ \case
  [] -> ([], Left (Error.InvalidInput "the script ran out"))
  first : rest -> (rest, first)

agent :: Stage -> Agent IO
agent stage =
  Agent
    { provider = Provider.Claude
    , prompt = \prompt listener -> do
        modifyIORef' stage.prompts (prompt :)
        count <- length <$> readIORef stage.prompts
        listener.emit (Event.Text "…")
        asked <- readIORef stage.asking
        answers <- traverse listener.respond asked
        modifyIORef' stage.answers (<> answers)
        fmap
          (\text -> Completion {sessionId = "s" <> Text.pack (show count), text})
          <$> next stage.replies
    }

verifier :: [Library] -> Stage -> Verifier IO
verifier libraries stage =
  Verifier
    { name = "scripted"
    , libraries
    , check = \inquiry -> modifyIORef' stage.inquiries (inquiry :) >> next stage.reports
    }

operator :: Stage -> Interaction.Response -> Operator IO
operator stage response =
  Operator
    { emit = \event -> modifyIORef' stage.events (event :)
    , respond = \request -> modifyIORef' stage.requests (request :) >> pure response
    }

display :: Event -> Text
display = \case
  Event.Verification Activity.Progress {stage, attempt} ->
    Text.pack (show stage <> " " <> show attempt)
  Event.Verification Activity.Verified {} -> "verified"
  Event.Verification Activity.Refuted {} -> "refuted"
  Event.Verification Activity.Unverified {} -> "unverified"
  Event.Verification Activity.Abandoned {} -> "abandoned"
  Event.Text _ -> "text"
  Event.Status _ -> "status"
  _ -> "other"

play :: Interaction.Response -> [Either Error Text] -> [Either Error Report] -> IO Result
play = playWith []

playWith
  :: [Library]
  -> Interaction.Response
  -> [Either Error Text]
  -> [Either Error Report]
  -> IO Result
playWith = playAsking []

playAsking
  :: [Interaction.Request]
  -> [Library]
  -> Interaction.Response
  -> [Either Error Text]
  -> [Either Error Report]
  -> IO Result
playAsking asking libraries response replies reports = do
  stage <-
    Stage
      <$> newIORef replies
      <*> newIORef []
      <*> newIORef reports
      <*> newIORef []
      <*> newIORef []
      <*> newIORef []
      <*> newIORef asking
      <*> newIORef []
  claim <- either (const (assertFailure "invalid claim")) pure (Claim.validate "n + 0 = n")
  (conversation, outcome) <-
    VerifyClaim.run
      (agent stage)
      (verifier libraries stage)
      (operator stage response)
      (Conversation.start Nothing Provider.Claude Prompt.defaultOptions)
      claim
  (Result outcome conversation . reverse <$> readIORef stage.prompts)
    <*> (reverse <$> readIORef stage.inquiries)
    <*> (reverse <$> readIORef stage.requests)
    <*> (map display . reverse <$> readIORef stage.events)
    <*> readIORef stage.answers

lastOf :: [a] -> Maybe a
lastOf = foldl' (const Just) Nothing

fenced :: Text -> Either Error Text
fenced body = Right ("Here you go.\n```lean\n" <> body <> "\n```")

stated :: Either Error Text
stated = fenced "∀ n : Nat, n + 0 = n"

argued :: Either Error Text
argued = fenced "intro n\nomega"

screened :: Either Error Report
screened = Right Report {diagnostics = [], axioms = Nothing}

accepted :: Either Error Report
accepted = Right Report {diagnostics = [], axioms = Just ["propext"]}

refused :: Either Error Report
refused =
  Right
    Report
      { diagnostics =
          [ Diagnostic
              { severity = Diagnostic.Failure
              , line = 2
              , column = 0
              , message = "omega could not prove the goal"
              }
          ]
      , axioms = Just ["sorryAx"]
      }

showInquiry :: Inquiry -> Text
showInquiry = \case
  Inquiry.WellFormed statement -> "well-formed " <> Statement.toText statement
  Inquiry.Holds statement proof ->
    "holds " <> Statement.toText statement <> " by " <> Proof.toText proof
  Inquiry.Fails statement proof ->
    "fails " <> Statement.toText statement <> " by " <> Proof.toText proof

tests :: [TestTree]
tests =
  [ testCase "a claim is formalized, confirmed, proved and checked" $ do
      result <- play Interaction.Allow [stated, argued] [screened, accepted]
      case result.outcome of
        Verification.Proved {axioms} -> assertEqual "axioms" ["propext"] axioms
        other -> assertFailure ("unexpected outcome " <> show other)
      assertEqual
        "inquiries"
        ["well-formed ∀ n : Nat, n + 0 = n", "holds ∀ n : Nat, n + 0 = n by intro n\nomega"]
        (map showInquiry result.inquiries)
      assertEqual
        "confirmation"
        [ Interaction.StatementApproval
            { claim = "n + 0 = n"
            , definitions = Nothing
            , statement = "∀ n : Nat, n + 0 = n"
            }
        ]
        result.requests
      assertEqual
        "events"
        [ "Formalizing 1"
        , "text"
        , "Screening 1"
        , "Confirming 1"
        , "Proving 1"
        , "text"
        , "Checking 1"
        , "verified"
        ]
        result.events
  , testCase "agent turns continue one conversation" $ do
      result <- play Interaction.Allow [stated, argued] [screened, accepted]
      assertEqual "sessions sent" [Nothing, Just "s1"] (map (.sessionId) result.prompts)
      assertEqual "latest session" (Just "s2") (Conversation.sessionId result.conversation)
      assertEqual "turns" 2 (length (Conversation.turns result.conversation))
  , testCase "the verifier's imported modules are named in every request" $ do
      let libraries = fromRight [] (Library.parse "Mathlib")
      result <- playWith libraries Interaction.Allow [stated, argued] [screened, accepted]
      assertEqual
        "requests"
        [True, True]
        (map (Text.isInfixOf "already imported: Mathlib." . (.text)) result.prompts)
  , testCase "a refutation is checked as the negation and reported as refuted" $ do
      result <-
        play
          Interaction.Allow
          [stated, Right "It is false.\n```refutation\nintro h\nomega\n```"]
          [screened, accepted]
      case result.outcome of
        Verification.Refuted {axioms} -> assertEqual "axioms" ["propext"] axioms
        other -> assertFailure ("unexpected outcome " <> show other)
      assertEqual
        "second inquiry"
        (Just True)
        (Text.isPrefixOf "fails " . showInquiry <$> lastOf result.inquiries)
      assertEqual "last event" (Just "refuted") (lastOf result.events)
  , testCase "requests the agent makes during a verification turn are declined unasked" $ do
      let command = Interaction.CommandApproval {command = Just "lean --version", reason = Nothing}
      result <- playAsking [command] [] Interaction.Allow [stated, argued] [screened, accepted]
      assertEqual "answers" [Interaction.Deny, Interaction.Deny] result.answers
      assertEqual
        "only the statement reaches the user"
        [True]
        [ case asked of
            Interaction.StatementApproval {} -> True
            _ -> False
        | asked <- result.requests
        ]
      assertEqual "notices" 2 (length (filter (== "status") result.events))
      case result.outcome of
        Verification.Proved {} -> pure ()
        other -> assertFailure ("unexpected outcome " <> show other)
  , testCase "a declined statement is never proved" $ do
      result <- play Interaction.Deny [stated, argued] [screened, accepted]
      case result.outcome of
        Verification.Abandoned statement ->
          assertEqual "statement" "∀ n : Nat, n + 0 = n" (Statement.toText statement)
        other -> assertFailure ("unexpected outcome " <> show other)
      assertEqual "agent turns" 1 (length result.prompts)
      assertEqual "checks" 1 (length result.inquiries)
  , testCase "a cancelled confirmation abandons the claim" $ do
      result <- play Interaction.Cancelled [stated, argued] [screened, accepted]
      case result.outcome of
        Verification.Abandoned _ -> pure ()
        other -> assertFailure ("unexpected outcome " <> show other)
  , testCase "a rejected proof is sent back with the diagnostics" $ do
      result <- play Interaction.Allow [stated, argued, argued] [screened, refused, accepted]
      case result.outcome of
        Verification.Proved {} -> pure ()
        other -> assertFailure ("unexpected outcome " <> show other)
      case result.prompts of
        [_, _, retry] -> do
          assertBool
            "diagnostics"
            ("line 2, column 0: omega could not prove the goal" `Text.isInfixOf` retry.text)
          assertBool "previous proof" ("intro n\nomega" `Text.isInfixOf` retry.text)
        _ -> assertFailure "expected three agent turns"
      assertEqual "confirmed once" 1 (length result.requests)
  , testCase "proving stops after its attempts" $ do
      result <-
        play
          Interaction.Allow
          [stated, argued, argued, argued, argued]
          [screened, refused, refused, refused, accepted]
      case result.outcome of
        Verification.Unverified {subject, reason} -> do
          assertEqual
            "statement"
            (Just "∀ n : Nat, n + 0 = n")
            (Statement.toText <$> subject)
          assertBool "reason" ("omega could not prove the goal" `Text.isInfixOf` reason)
        other -> assertFailure ("unexpected outcome " <> show other)
      assertEqual "agent turns" 4 (length result.prompts)
      assertEqual "checks" 4 (length result.inquiries)
      assertEqual "last event" "unverified" (last result.events)
  , testCase "a draft that is not admitted never reaches the verifier" $ do
      result <- play Interaction.Allow [Right "It is obvious.", fenced "sorry"] [screened]
      case result.outcome of
        Verification.Unverified {subject} -> assertEqual "no statement" Nothing subject
        other -> assertFailure ("unexpected outcome " <> show other)
      assertEqual "checks" 0 (length result.inquiries)
      assertEqual "confirmations" 0 (length result.requests)
  , testCase "an agent failure ends the verification" $ do
      result <- play Interaction.Allow [Left Error.TimedOut] [screened]
      assertEqual "outcome" (Verification.Failed Error.TimedOut) result.outcome
      assertEqual "checks" 0 (length result.inquiries)
      assertEqual "no turn recorded" 0 (length (Conversation.turns result.conversation))
  , testCase "a verifier failure ends the verification and keeps the conversation" $ do
      result <- play Interaction.Allow [stated] [Left (Error.VerifierNotFound "lean")]
      assertEqual
        "outcome"
        (Verification.Failed (Error.VerifierNotFound "lean"))
        result.outcome
      assertEqual "confirmations" 0 (length result.requests)
      assertEqual "turns" 1 (length (Conversation.turns result.conversation))
  ]
