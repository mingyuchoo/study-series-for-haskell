module Presentation.Checks
  ( repaired
  , repairSetting
  , setRepair
  , mended
  , setCheck
  , runCheck
  , setRunner
  , probe
  , prove
  , setChecking
  , showProof
  , verificationEvent
  , verificationFinished
  , propertyFinished
  ) where

import Chat.Conversation (Conversation)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Provider qualified as Provider
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as VerificationActivity
import Presentation.Command (Checking)
import Presentation.Command qualified as Command
import Presentation.Inspection qualified as Inspection
import Presentation.Model
import Presentation.Render qualified as Render
import Presentation.Transcript qualified as Transcript
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.Proof qualified as Proof
import Reasoning.PropertyTest qualified as PropertyTest
import Reasoning.Repair qualified as Repair
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Reasoning.Verification (Outcome)
import Reasoning.Verification qualified as Verification

signalled :: Model -> Repair.Signal -> (Model, Repair.Move)
signalled model signal = case model.inspection.mending of
  Nothing -> (halted model, Repair.Wait)
  Just limit -> (inspected model (\current -> current {repair = next}), move)
    where
      (next, move) = Repair.step limit model.inspection.repair signal

repaired :: Model -> Repair.Signal -> Model
repaired model signal = case signalled model signal of
  (next, Repair.Ask {attempt, limit}) -> asking next (Just (attempt, limit))
  (next, Repair.Stop outcome) -> concluded (asking next Nothing) outcome
  (next, Repair.Wait) -> asking next Nothing

asking :: Model -> Maybe (Int, Int) -> Model
asking model mend = inspected model (\current -> current {mend})

concluded :: Model -> Repair.Outcome -> Model
concluded model outcome = push model (entry label)
  where
    label = Render.repair (Provider.displayName model.provider) outcome
    entry = case outcome of
      Repair.Repaired {} -> Transcript.Verified
      Repair.Exhausted {} -> Transcript.Failure
      Repair.Unchanged {} -> Transcript.Failure

repairSetting :: Model -> Text
repairSetting model = case model.inspection.mending of
  Nothing -> "Automatic repair is off; use /repair N to turn it on."
  Just limit ->
    "Automatic repair: when the project check fails, "
      <> Provider.displayName model.provider
      <> " is asked to fix it and the check runs again, at most "
      <> Text.pack (show (Repair.allowed limit))
      <> " time(s). Tool requests are still put to you."
      <> unset
  where
    unset
      | isJust model.inspection.check = ""
      | otherwise = " No project check is set yet; use /check COMMAND."

setRepair :: Model -> Maybe Text -> Model
setRepair model = \case
  Nothing ->
    notice
      (inspected (halted model) (\current -> current {mending = Nothing}))
      "Automatic repair is off."
  Just text -> case Repair.admit text of
    Left reason -> failure model reason
    Right limit -> notice chosen (repairSetting chosen)
      where
        chosen = inspected model (\current -> current {mending = Just limit})

mended :: Model -> ProjectCheck.Command -> Int -> Int -> (Model, [Action])
mended model command attempt limit =
  begin
    ( inspected
        (notice (asking model Nothing) label)
        (Inspection.briefed Nothing . Inspection.rested)
    )
      { reply = Silent
      }
    ("Waiting for " <> agent <> " to repair (attempt " <> count <> ")")
    [ SendRepair
        model.conversation
        (ProjectCheck.attach (Just report) (Repair.request attempt limit))
        model.inspection.checking
    ]
  where
    agent = Provider.displayName model.provider
    count = Text.pack (show attempt) <> "/" <> Text.pack (show limit)
    label = "Repair attempt " <> count <> ": asking " <> agent <> " to fix the failed check."
    report =
      fromMaybe
        ("The project check `" <> ProjectCheck.toText command <> "` failed.")
        model.inspection.briefing

setCheck :: Model -> Maybe Text -> Model
setCheck model = \case
  Nothing ->
    notice
      (inspected (halted model) (\current -> (Inspection.settled current) {check = Nothing}))
      "The project check is off."
  Just text -> case ProjectCheck.admit text of
    Left reason -> failure model reason
    Right command ->
      notice
        (inspected model (\current -> current {check = Just command}))
        ( "Project check: "
            <> ProjectCheck.toText command
            <> " · runs after a turn in which the agent may have changed files, and on /check."
            <> " It runs in a sandbox: no network, and only the working directory keeps what it writes."
        )

runCheck :: Model -> (Model, [Action])
runCheck model = case model.inspection.check of
  Nothing -> (push model (Transcript.Failure "No project check is set; use /check COMMAND."), [])
  Just command -> begin model "Running the project check" [RunCheck command]

setRunner :: Model -> Maybe Text -> Model
setRunner model = \case
  Nothing ->
    notice
      (inspected model (\current -> current {runner = Nothing}))
      "The property runner is off."
  Just text -> case PropertyTest.admitRunner text of
    Left reason -> failure model reason
    Right chosen ->
      notice
        (inspected model (\current -> current {runner = Just chosen}))
        ( "Property tests run as: "
            <> PropertyTest.runnerText chosen
            <> " · in the working directory, in a sandbox without network access, after you confirm each one."
        )

probe :: Model -> Text -> (Model, [Action])
probe model text = case (model.inspection.runner, Claim.validate text) of
  (Nothing, _) ->
    ( push
        model
        ( Transcript.Failure
            "No property runner is set; use /runner EXT COMMAND, for example /runner py python3."
        )
    , []
    )
  (_, Left reason) -> (failure model reason, [])
  (Just chosen, Right claim) ->
    begin
      (push model (Transcript.User ("/property " <> Claim.toText claim))) {reply = Silent}
      ("Testing with " <> Provider.displayName model.provider)
      [TestProperty model.conversation chosen claim]

prove :: Model -> Text -> (Model, [Action])
prove model text = case Claim.validate text of
  Left reason -> (failure model reason, [])
  Right claim ->
    begin
      (push model (Transcript.User ("/prove " <> Claim.toText claim))) {reply = Silent}
      ("Verifying with " <> Provider.displayName model.provider <> " and Lean")
      [VerifyClaim model.conversation claim]

setChecking :: Model -> Checking -> Model
setChecking model chosen =
  notice (inspected model (\current -> current {checking = chosen})) $ case chosen of
    Command.CheckAsked ->
      "Lean claims in answers are checked; an answer without any is asked for them."
    Command.CheckStated -> "Lean claims in answers are checked."
    Command.NoChecking -> "Lean claims in answers are no longer checked."

showProof :: Model -> Model
showProof model = case model.inspection.proved of
  Nothing -> notice model "Nothing has been verified yet; use /prove CLAIM."
  Just (statement, body) ->
    push model (Transcript.Assistant ReplyFormat.Markdown (Render.proof statement body))

retried :: VerificationActivity.Stage -> Int -> Bool
retried stage attempt =
  attempt > 1
    && stage `elem` [VerificationActivity.Formalizing, VerificationActivity.Proving]

relabel :: Model -> Text -> Model
relabel model label = case model.phase of
  Working {pending} -> model {phase = Working {activity = label, pending}}
  Idle -> model

verificationEvent :: Model -> VerificationActivity -> Model
verificationEvent model reported = case reported of
  VerificationActivity.Progress {stage, attempt}
    | retried stage attempt ->
        notice (relabel model label) ("Rejected; trying again: " <> label)
    | otherwise -> relabel model label
  VerificationActivity.Verified {} -> push model (Transcript.Verified label)
  VerificationActivity.Refuted {} -> push model (Transcript.Refuted label)
  VerificationActivity.Checked {} -> push model (Transcript.Verified label)
  VerificationActivity.Unchecked {} -> notice model label
  VerificationActivity.Unverified {} -> push model (Transcript.Failure label)
  VerificationActivity.Abandoned {} -> notice model label
  VerificationActivity.Passed {} ->
    repaired (push (briefedWith Nothing) (Transcript.Verified label)) Repair.Fixed
  VerificationActivity.Broken {} ->
    repaired (push (briefedWith briefing) (Transcript.Failure label)) Repair.Broke
  VerificationActivity.Overran {} ->
    repaired (push (briefedWith briefing) (Transcript.Failure label)) Repair.Halted
  VerificationActivity.Unrefuted {} -> push model (Transcript.Verified label)
  VerificationActivity.Countered {} ->
    push (briefedWith (PropertyTest.briefing reported)) (Transcript.Refuted label)
  VerificationActivity.Untested {} -> push model (Transcript.Failure label)
  where
    label = Render.verification reported
    briefing = ProjectCheck.briefing reported
    briefedWith report = inspected model (Inspection.briefed report)

given :: Statement -> Text
given = maybe "" ((<> "\n\n") . Definitions.toText) . Statement.definitions

verificationFinished :: Model -> Either Error (Conversation, Outcome) -> Model
verificationFinished model = \case
  Left reason -> reportError settled reason
  Right (conversation, outcome) -> case outcome of
    Verification.Proved {statement, proof} ->
      shown (given statement <> Statement.toText statement, Proof.toText proof)
    Verification.Refuted {statement, proof} ->
      shown (given statement <> "¬ (" <> Statement.toText statement <> ")", Proof.toText proof)
    Verification.Failed reason -> reportError continued reason
    Verification.Unverified {} -> continued
    Verification.Abandoned _ -> continued
    where
      continued = settled {conversation}
      shown found = inspected continued (\current -> current {proved = Just found})
  where
    settled = model {reply = closeReply model.reply}

propertyFinished :: Model -> Either Error Conversation -> Model
propertyFinished model = \case
  Left reason -> reportError settled reason
  Right conversation -> settled {conversation}
  where
    settled = (inspected model Inspection.rested) {reply = closeReply model.reply}
