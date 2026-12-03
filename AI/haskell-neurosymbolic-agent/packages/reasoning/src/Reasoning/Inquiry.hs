module Reasoning.Inquiry
  ( Inquiry (..)
  ) where

import Reasoning.Proof (Proof)
import Reasoning.Statement (Statement)

data Inquiry
  = WellFormed Statement
  | Holds Statement Proof
  | Fails Statement Proof
  deriving stock (Eq, Show)
