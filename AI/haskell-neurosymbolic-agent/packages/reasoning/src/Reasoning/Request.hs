module Reasoning.Request
  ( Setback (..)
  , formalize
  , prove
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.Draft (Stance)
import Reasoning.Draft qualified as Draft
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement

data Setback = Setback
  { attempted :: Maybe (Stance, Text)
  , report :: Text
  }
  deriving stock (Eq, Show)

fenced :: Stance -> Text -> [Text]
fenced stance body = ["```" <> Draft.label stance, body, "```"]

block :: Text -> [Text]
block = fenced Draft.Affirmation

paragraphs :: [[Text]] -> Text
paragraphs = Text.intercalate "\n\n" . map (Text.intercalate "\n") . filter (not . null)

unaided :: Text
unaided = "- Do not use tools or run commands. Lean is run for you after you reply."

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
      , "- Do not write the theorem keyword, a name, a definition or a proof in that block."
      , "- If the claim is about code or about a function, type or structure that Lean does not already define, put the Lean definitions it needs in a second fenced code block labelled definitions, before the lean block. Use only def, abbrev, structure, inductive, class and instance; every function must be total; no theorems, sorry, axioms, partial or unsafe. Translate the code faithfully: the proposition is proved about these definitions, not about the original code."
      , unaided
      ]
    , maybe [] (\reason -> ["The previous attempt was rejected:", reason]) objection
    ]

prove :: [Library] -> Statement -> Maybe Setback -> Text
prove libraries statement setback =
  paragraphs
    [ ["Prove the following Lean 4 proposition."]
    , maybe
        []
        ( \given ->
            "The proposition is about these definitions, which are already in scope and cannot be changed:"
              : block (Definitions.toText given)
        )
        (Statement.definitions statement)
    , "Proposition:" : block (Statement.toText statement)
    ,
      [ "Rules:"
      , "- Reply with exactly one fenced code block labelled lean."
      , "- The block contains only the tactics that follow `by` in the proof of the proposition."
      , available libraries
      , "- Do not use sorry, new declarations or commands."
      , unaided
      , "- If the proposition is false, label the block refutation instead of lean and put in it only the tactics that follow `by` in the proof of ¬ (proposition)."
      ]
    , maybe [] (maybe [] (("Previous attempt:" :) . uncurry fenced) . (.attempted)) setback
    , maybe [] (\failed -> ["The previous attempt was rejected:", failed.report]) setback
    ]
