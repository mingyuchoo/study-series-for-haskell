module Kernel.VerificationActivity
  ( Stage (..)
  , VerificationActivity (..)
  ) where

import Data.Text (Text)

data Stage = Formalizing | Screening | Confirming | Proving | Checking | Auditing | Eliciting
  deriving stock (Eq, Show)

data VerificationActivity
  = Progress {stage :: Stage, attempt :: Int, limit :: Int}
  | Verified {statement :: Text, axioms :: [Text], modelled :: Bool}
  | Refuted {statement :: Text, axioms :: [Text], modelled :: Bool}
  | Checked {statement :: Text, axioms :: [Text]}
  | Unchecked {statement :: Text, reason :: Text}
  | Unverified {subject :: Maybe Text, reason :: Text}
  | Abandoned {statement :: Text}
  deriving stock (Eq, Show)
