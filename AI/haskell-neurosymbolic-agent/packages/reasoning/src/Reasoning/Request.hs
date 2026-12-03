module Reasoning.Request
  ( Setback (..)
  , formalize
  , prove
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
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

formalize :: Claim -> Maybe Text -> Text
formalize claim objection =
  paragraphs
    [ ["Formalize the following claim as a single Lean 4 proposition."]
    , ["Claim:", Claim.toText claim]
    ,
      [ "Rules:"
      , "- Reply with exactly one fenced code block labelled lean."
      , "- The block contains only the proposition, such as: ∀ n : Nat, n + 0 = n"
      , "- Use core Lean 4 only. Nothing can be imported."
      , "- Do not write the theorem keyword, a name, a definition or a proof."
      ]
    , maybe [] (\reason -> ["The previous attempt was rejected:", reason]) objection
    ]

prove :: Statement -> Maybe Setback -> Text
prove statement setback =
  paragraphs
    [ ["Prove the following Lean 4 proposition."]
    , "Proposition:" : block (Statement.toText statement)
    ,
      [ "Rules:"
      , "- Reply with exactly one fenced code block labelled lean."
      , "- The block contains only the tactics that follow `by` in the proof of the proposition."
      , "- Use core Lean 4 only. Nothing can be imported."
      , "- Do not use sorry, new declarations or commands."
      ]
    , maybe [] (maybe [] (("Previous attempt:" :) . block) . (.attempted)) setback
    , maybe [] (\failed -> ["The previous attempt was rejected:", failed.report]) setback
    ]
