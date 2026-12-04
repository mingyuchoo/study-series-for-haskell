module Reasoning.Verification
  ( Verification (..)
  , Outcome (..)
  , Signal (..)
  , Need (..)
  , start
  , step
  , need
  , run
  , outcome
  ) where

import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim (Claim)
import Reasoning.Definitions qualified as Definitions
import Reasoning.Draft (Stance)
import Reasoning.Draft qualified as Draft
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library (Library)
import Reasoning.Policy qualified as Policy
import Reasoning.Proof (Proof)
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report)
import Reasoning.Request (Setback (Setback))
import Reasoning.Request qualified as Request
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Reasoning.Verdict qualified as Verdict

{-@ data Outcome
      = Proved {settled :: Statement, argument :: Proof, grounds :: [Text]}
      | Refuted {settled :: Statement, argument :: Proof, grounds :: [Text]}
      | Unverified {subject :: Maybe Statement, reason :: Text}
      | Abandoned {dropped :: Statement}
      | Failed {failure :: Error}
  @-}
data Outcome
  = Proved {statement :: Statement, proof :: Proof, axioms :: [Text]}
  | Refuted {statement :: Statement, proof :: Proof, axioms :: [Text]}
  | Unverified {subject :: Maybe Statement, reason :: Text}
  | Abandoned Statement
  | Failed Error
  deriving stock (Eq, Show)

data Verification
  = Formalizing {claim :: Claim, attempt :: Int, objection :: Maybe Text}
  | Screening {claim :: Claim, attempt :: Int, statement :: Statement}
  | Confirming {claim :: Claim, statement :: Statement}
  | Proving {statement :: Statement, attempt :: Int, setback :: Maybe Setback}
  | Checking {statement :: Statement, attempt :: Int, stance :: Stance, proof :: Proof}
  | Concluded Outcome
  deriving stock (Eq, Show)

data Signal
  = Drafted Text
  | Checked Report
  | Approved
  | Declined
  | Broke Error
  deriving stock (Eq, Show)

{-@ data Need
      = Draft {wanted :: Text}
      | Check {inquiry :: Inquiry}
      | Confirm {proposed :: Claim, formalized :: Statement}
      | Done {result :: Outcome}
  @-}
data Need
  = Draft Text
  | Check Inquiry
  | Confirm {claim :: Claim, statement :: Statement}
  | Done Outcome
  deriving stock (Eq, Show)

progress :: Activity.Stage -> Int -> Int -> [Event]
progress stage attempt limit = [Event.Verification Activity.Progress {stage, attempt, limit}]

activity :: Verification -> [Event]
activity = \case
  Formalizing {attempt} ->
    progress Activity.Formalizing attempt Policy.formalizationAttempts
  Screening {attempt} -> progress Activity.Screening attempt Policy.formalizationAttempts
  Confirming {} -> progress Activity.Confirming 1 1
  Proving {attempt} -> progress Activity.Proving attempt Policy.proofAttempts
  Checking {attempt} -> progress Activity.Checking attempt Policy.proofAttempts
  Concluded concluded -> map Event.Verification (summary concluded)

summary :: Outcome -> [VerificationActivity]
summary = \case
  Proved {statement, axioms} ->
    [ Activity.Verified
        { statement = Statement.toText statement
        , axioms
        , modelled = modelled statement
        }
    ]
  Refuted {statement, axioms} ->
    [ Activity.Refuted
        { statement = Statement.toText statement
        , axioms
        , modelled = modelled statement
        }
    ]
  Unverified {subject, reason} ->
    [Activity.Unverified {subject = Statement.toText <$> subject, reason}]
  Abandoned statement -> [Activity.Abandoned {statement = Statement.toText statement}]
  Failed _ -> []

modelled :: Statement -> Bool
modelled statement = case Statement.definitions statement of
  Just _ -> True
  Nothing -> False

formal :: Text -> Either Text Statement
formal reply = do
  statement <- draft Statement.admit reply
  case Draft.definitions reply of
    Nothing -> Right statement
    Just body -> (`Statement.define` statement) <$> Definitions.admit body

enter :: Verification -> (Verification, [Event])
enter state = (state, activity state)

start :: Claim -> (Verification, [Event])
start claim = enter Formalizing {claim, attempt = 1, objection = Nothing}

draft :: (Text -> Either Text a) -> Text -> Either Text a
draft admit = maybe (Left Draft.missing) admit . Draft.extract

argue :: Text -> Either Text (Stance, Proof)
argue reply = case Draft.argument reply of
  Nothing -> Left Draft.missing
  Just (stance, body) -> (stance,) <$> Proof.admit body

conclude :: Stance -> Statement -> Proof -> [Text] -> Outcome
conclude = \case
  Draft.Affirmation -> \statement proof axioms -> Proved {statement, proof, axioms}
  Draft.Refutation -> \statement proof axioms -> Refuted {statement, proof, axioms}

reformalize :: Claim -> Int -> Text -> (Verification, [Event])
reformalize claim attempt reason
  | attempt >= Policy.formalizationAttempts =
      enter (Concluded Unverified {subject = Nothing, reason})
  | otherwise = enter Formalizing {claim, attempt = attempt + 1, objection = Just reason}

reprove :: Statement -> Int -> Setback -> (Verification, [Event])
reprove statement attempt setback
  | attempt >= Policy.proofAttempts =
      enter (Concluded Unverified {subject = Just statement, reason = setback.report})
  | otherwise = enter Proving {statement, attempt = attempt + 1, setback = Just setback}

step :: Verification -> Signal -> (Verification, [Event])
step state signal = case (state, signal) of
  (Concluded _, _) -> (state, [])
  (_, Broke failure) -> enter (Concluded (Failed failure))
  (Formalizing {claim, attempt}, Drafted reply) ->
    either
      (reformalize claim attempt)
      (\statement -> enter Screening {claim, attempt, statement})
      (formal reply)
  (Screening {claim, attempt, statement}, Checked report) -> case Policy.screen report of
    [] -> enter Confirming {claim, statement}
    failures -> reformalize claim attempt (Policy.feedback failures)
  (Confirming {statement}, Approved) ->
    enter Proving {statement, attempt = 1, setback = Nothing}
  (Confirming {statement}, Declined) -> enter (Concluded (Abandoned statement))
  (Proving {statement, attempt}, Drafted reply) -> case argue reply of
    Right (stance, proof) -> enter Checking {statement, attempt, stance, proof}
    Left reason ->
      reprove statement attempt Setback {attempted = Nothing, report = reason}
  (Checking {statement, attempt, stance, proof}, Checked report) -> case Policy.judge report of
    Verdict.Verified {axioms} -> enter (Concluded (conclude stance statement proof axioms))
    Verdict.Rejected reason ->
      reprove
        statement
        attempt
        Setback
          { attempted = Just (stance, Proof.toText proof)
          , report = Policy.explain reason
          }
  _ -> (state, [])

need :: [Library] -> Verification -> Need
need libraries = \case
  Formalizing {claim, objection} -> Draft (Request.formalize libraries claim objection)
  Screening {statement} -> Check (Inquiry.WellFormed statement)
  Confirming {claim, statement} -> Confirm {claim, statement}
  Proving {statement, setback} -> Draft (Request.prove libraries statement setback)
  Checking {statement, stance = Draft.Affirmation, proof} -> Check (Inquiry.Holds statement proof)
  Checking {statement, stance = Draft.Refutation, proof} -> Check (Inquiry.Fails statement proof)
  Concluded concluded -> Done concluded

run :: Claim -> [Signal] -> (Verification, [Event])
run claim signals = (final, reverse emitted)
  where
    (initial, announced) = start claim
    (final, emitted) = foldl' advance (initial, reverse announced) signals
    advance (state, events) signal =
      let (next, new) = step state signal
       in (next, reverse new <> events)

outcome :: Verification -> Maybe Outcome
outcome = \case
  Concluded concluded -> Just concluded
  _ -> Nothing
