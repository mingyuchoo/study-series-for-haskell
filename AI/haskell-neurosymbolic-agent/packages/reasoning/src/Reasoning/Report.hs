module Reasoning.Report
  ( Report (..)
  , failures
  ) where

import Data.Text (Text)
import Reasoning.Diagnostic (Diagnostic)
import Reasoning.Diagnostic qualified as Diagnostic

data Report = Report
  { diagnostics :: [Diagnostic]
  , axioms :: Maybe [Text]
  }
  deriving stock (Eq, Show)

failures :: Report -> [Diagnostic]
failures report = filter Diagnostic.isFailure report.diagnostics
