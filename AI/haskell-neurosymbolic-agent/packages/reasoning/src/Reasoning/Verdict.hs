module Reasoning.Verdict
  ( Verdict (..)
  , Reason (..)
  ) where

import Data.Text (Text)
import Reasoning.Diagnostic (Diagnostic)

data Reason
  = Errors [Diagnostic]
  | Incomplete
  | ForeignAxioms [Text]
  | Unconfirmed
  deriving stock (Eq, Show)

data Verdict
  = Verified {axioms :: [Text]}
  | Rejected Reason
  deriving stock (Eq, Show)
