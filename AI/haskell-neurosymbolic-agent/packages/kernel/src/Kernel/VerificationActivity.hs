module Kernel.VerificationActivity
  ( Stage (..)
  , VerificationActivity (..)
  ) where

import Data.Text (Text)

data Stage
  = Formalizing
  | Screening
  | Confirming
  | Proving
  | Checking
  | Auditing
  | Eliciting
  | Testing
  | Composing
  | Reviewing
  | Probing
  deriving stock (Eq, Show)

data VerificationActivity
  = Progress {stage :: Stage, attempt :: Int, limit :: Int}
  | Verified {statement :: Text, axioms :: [Text], modelled :: Bool}
  | Refuted {statement :: Text, axioms :: [Text], modelled :: Bool}
  | Checked {statement :: Text, axioms :: [Text]}
  | Unchecked {statement :: Text, reason :: Text}
  | Unverified {subject :: Maybe Text, reason :: Text}
  | Abandoned {statement :: Text}
  | Passed {command :: Text, seconds :: Int}
  | Broken
      { command :: Text
      , status :: Int
      , seconds :: Int
      , output :: [Text]
      , sites :: [Text]
      }
  | Overran {command :: Text, seconds :: Int}
  | Unrefuted {claim :: Text, seconds :: Int, output :: [Text]}
  | Countered {claim :: Text, seconds :: Int, output :: [Text]}
  | Untested {claim :: Text, reason :: Text, output :: [Text]}
  deriving stock (Eq, Show)
