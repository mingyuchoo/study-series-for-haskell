module Reasoning.Diagnostic
  ( Severity (..)
  , Diagnostic (..)
  , isFailure
  , render
  ) where

import Data.Text (Text)
import Data.Text qualified as Text

data Severity = Information | Warning | Failure
  deriving stock (Eq, Show)

data Diagnostic = Diagnostic
  { severity :: Severity
  , line :: Int
  , column :: Int
  , message :: Text
  }
  deriving stock (Eq, Show)

isFailure :: Diagnostic -> Bool
isFailure diagnostic = diagnostic.severity == Failure

render :: Diagnostic -> Text
render diagnostic =
  "line "
    <> Text.pack (show diagnostic.line)
    <> ", column "
    <> Text.pack (show diagnostic.column)
    <> ": "
    <> diagnostic.message
