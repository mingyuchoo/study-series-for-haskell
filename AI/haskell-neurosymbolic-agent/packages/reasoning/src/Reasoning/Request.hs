module Reasoning.Request
  ( Setback (..)
  , formalize
  , prove
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement

data Setback = Setback
  { attempted :: Maybe Text
  , report :: Text
  }
  deriving stock (Eq, Show)

block :: Text -> [Text]
block body = ["```lean", body, "```"]

paragraphs :: [[Text]] -> Text
paragraphs = Text.intercalate "\n\n" . map (Text.intercalate "\n") . filter (not . null)

available :: [Library] -> Text
available = \case
  [] -> "- Use core Lean 4 only. Nothing can be imported."
  libraries ->
    "- These modules are already imported: "
      <> Text.intercalate ", " (map Library.toText libraries)
      <> ". Do not write import lines."

formalize :: [Library] -> Claim -> Maybe Text -> Text
formalize libraries claim objection =
  paragraphs
    [ ["Formalize the following claim as a single Lean 4 proposition."]
    , ["Claim:", Claim.toText claim]
    ,
      [ "Rules:"
      , "- Reply with exactly one fenced code block labelled lean."
      , "- The block contains only the proposition, such as: ∀ n : Nat, n + 0 = n"
      , available libraries
      , "- Do not write the theorem keyword, a name, a definition or a proof."
      ]
    , maybe [] (\reason -> ["The previous attempt was rejected:", reason]) objection
    ]

prove :: [Library] -> Statement -> Maybe Setback -> Text
prove libraries statement setback =
  paragraphs
    [ ["Prove the following Lean 4 proposition."]
    , "Proposition:" : block (Statement.toText statement)
    ,
      [ "Rules:"
      , "- Reply with exactly one fenced code block labelled lean."
      , "- The block contains only the tactics that follow `by` in the proof of the proposition."
      , available libraries
      , "- Do not use sorry, new declarations or commands."
      ]
    , maybe [] (maybe [] (("Previous attempt:" :) . block) . (.attempted)) setback
    , maybe [] (\failed -> ["The previous attempt was rejected:", failed.report]) setback
    ]
