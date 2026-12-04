module Presentation.Render
  ( event
  , verification
  , proof
  , authStatus
  , signedOut
  , models
  , failure
  , tool
  , files
  , repair
  , session
  , modelChoice
  , directory
  ) where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model)
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as VerificationActivity
import Reasoning.Repair qualified as Repair

authorization :: Text -> Maybe Text -> Text
authorization url = \case
  Just code -> "Open this link and enter code " <> code <> ":\n  " <> url
  Nothing -> "Open this link to sign in:\n  " <> url

stage :: VerificationActivity.Stage -> Text
stage = \case
  VerificationActivity.Formalizing -> "Formalizing the claim"
  VerificationActivity.Screening -> "Checking the statement"
  VerificationActivity.Confirming -> "Waiting for the statement to be confirmed"
  VerificationActivity.Proving -> "Writing a proof"
  VerificationActivity.Checking -> "Checking the proof"
  VerificationActivity.Auditing -> "Checking a claim"
  VerificationActivity.Eliciting -> "Asking for the claims behind the answer"
  VerificationActivity.Testing -> "Running the project check"
  VerificationActivity.Composing -> "Writing a property test"
  VerificationActivity.Reviewing -> "Waiting for the property test to be confirmed"
  VerificationActivity.Probing -> "Searching for a counterexample"

axiomList :: [Text] -> Text
axiomList = \case
  [] -> "no axioms"
  axioms -> "axioms: " <> Text.intercalate ", " axioms

verification :: VerificationActivity -> Text
verification = \case
  VerificationActivity.Progress {stage = VerificationActivity.Auditing, attempt, limit} ->
    "Checking claim "
      <> Text.pack (show attempt)
      <> " of "
      <> Text.pack (show limit)
      <> " with Lean"
  VerificationActivity.Progress {stage = current, attempt, limit}
    | limit > 1 ->
        stage current
          <> " (attempt "
          <> Text.pack (show attempt)
          <> "/"
          <> Text.pack (show limit)
          <> ")"
    | otherwise -> stage current
  VerificationActivity.Verified {statement, axioms, modelled} ->
    "✔ Verified · " <> statement <> " · " <> axiomList axioms <> scope modelled
  VerificationActivity.Refuted {statement, axioms, modelled} ->
    "✘ Refuted · "
      <> statement
      <> " · Lean checked a proof of the negation · "
      <> axiomList axioms
      <> scope modelled
  VerificationActivity.Checked {statement, axioms} ->
    "✔ Lean-checked · " <> statement <> " · " <> axiomList axioms
  VerificationActivity.Unchecked {statement, reason} ->
    "✘ Not checked · " <> statement <> "\n" <> reason
  VerificationActivity.Unverified {subject, reason} ->
    "✘ Unverified" <> maybe "" (" · " <>) subject <> "\n" <> reason
  VerificationActivity.Abandoned {statement} -> "Abandoned · " <> statement
  VerificationActivity.Passed {command, seconds} ->
    "✔ Check passed · " <> command <> " · " <> duration seconds <> " · run by the harness"
  VerificationActivity.Broken {command, status, seconds, output} ->
    Text.intercalate
      "\n"
      ( ( "✘ Check failed · "
            <> command
            <> " · exit status "
            <> Text.pack (show status)
            <> " · "
            <> duration seconds
            <> " · run by the harness"
        )
          : output
      )
  VerificationActivity.Overran {command, seconds} ->
    "✘ Check did not finish · " <> command <> " · stopped after " <> duration seconds
  VerificationActivity.Unrefuted {claim, seconds, output} ->
    Text.intercalate
      "\n"
      ( ( "✔ No counterexample found · "
            <> claim
            <> " · "
            <> duration seconds
            <> " · by the test you confirmed, not a proof"
        )
          : output
      )
  VerificationActivity.Countered {claim, seconds, output} ->
    Text.intercalate
      "\n"
      ( ("✘ Counterexample · " <> claim <> " · " <> duration seconds <> " · run by the harness")
          : output
      )
  VerificationActivity.Untested {claim, reason, output} ->
    Text.intercalate "\n" (("✘ Not tested · " <> claim) : reason : output)

duration :: Int -> Text
duration seconds = Text.pack (show seconds) <> "s"

scope :: Bool -> Text
scope = \case
  True -> " · about the Lean definitions you confirmed, not the original code"
  False -> ""

proof :: Text -> Text -> Text
proof statement body =
  Text.intercalate
    "\n"
    ["Statement:", "```lean", statement, "```", "Proof:", "```lean", body, "```"]

event :: Event -> Maybe Text
event = \case
  Event.Authorization {url, code} -> Just (authorization url code)
  Event.Status message -> Just message
  Event.Session _ -> Nothing
  Event.Text _ -> Nothing
  Event.Tool _ -> Nothing
  Event.Verification activity -> Just (verification activity)

signedOut :: Provider -> Text
signedOut provider = Provider.displayName provider <> ": signed out; use /login to sign in"

identity :: AuthStatus -> Text
identity status = case (status.account, status.authMethod) of
  (Just account, Just method) -> " as " <> account <> " (" <> method <> ")"
  (Just account, Nothing) -> " as " <> account
  (Nothing, Just method) -> " (" <> method <> ")"
  (Nothing, Nothing) -> ""

authStatus :: Provider -> AuthStatus -> Text
authStatus provider status
  | status.authenticated = Provider.displayName provider <> ": signed in" <> identity status
  | otherwise = signedOut provider

model :: Model -> Text
model entry
  | entry.name == entry.id = entry.id
  | otherwise = entry.id <> "\t" <> entry.name

models :: [Model] -> [Text]
models = map model

failure :: Error -> Text
failure reason = "error: " <> Error.toMessage reason

toolStatus :: ToolActivity.Status -> Text
toolStatus = \case
  ToolActivity.Pending -> "pending"
  ToolActivity.Running -> "running"
  ToolActivity.Completed -> "completed"
  ToolActivity.Failed -> "failed"

maxSubject :: Int
maxSubject = 80

brief :: Text -> Text
brief text
  | Text.length line > maxSubject = Text.take (maxSubject - 1) line <> "…"
  | otherwise = line
  where
    line = Text.unwords (Text.words text)

tool :: ToolActivity -> Text
tool activity = Text.intercalate " · " ((label <> " " <> toolStatus activity.status) : details)
  where
    label = fromMaybe "tool" activity.name
    subject = filter (not . (`Text.isInfixOf` label)) (maybe [] (pure . brief) activity.subject)
    shown = Text.unwords (label : subject)
    unnamed = filter (not . (`Text.isInfixOf` shown)) (ToolActivity.edited activity)
    details = subject <> [files unnamed | not (null unnamed)]

maxFiles :: Int
maxFiles = 6

files :: [Text] -> Text
files paths
  | null hidden = Text.intercalate ", " shown
  | otherwise =
      Text.intercalate ", " shown <> " and " <> Text.pack (show (length hidden)) <> " more"
  where
    (shown, hidden) = splitAt maxFiles paths

repair :: Text -> Repair.Outcome -> Text
repair agent = \case
  Repair.Repaired {attempts} ->
    "✔ Repaired · the check passes after " <> tries attempts <> " by " <> agent
  Repair.Exhausted {attempts} ->
    "✘ Not repaired · the check still fails after " <> tries attempts <> "; repair stopped"
  Repair.Unchanged {attempts} ->
    "✘ Not repaired · repair attempt "
      <> Text.pack (show attempts)
      <> " changed no files; repair stopped"
  where
    tries count
      | count == 1 = "1 repair attempt"
      | otherwise = Text.pack (show count) <> " repair attempts"

session :: Text -> Text
session identifier = "session: " <> identifier

modelChoice :: Maybe Text -> Text
modelChoice = \case
  Just chosen -> "Using model " <> chosen <> " from the next message."
  Nothing -> "Using the default model from the next message."

directory :: Int -> Text -> Text
directory room path
  | Text.length path > room = "…" <> Text.takeEnd (max 0 (room - 1)) path
  | otherwise = path
