{-@ LIQUID "--no-totality" @-}
module Reasoning.Audit
  ( Assertion (..)
  , label
  , separator
  , maxAssertions
  , instruction
  , inquiry
  , assertions
  , examine
  , finding
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Draft qualified as Draft
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Reasoning.Policy qualified as Policy
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report)
import Reasoning.Statement qualified as Statement
import Reasoning.Verdict qualified as Verdict

data Assertion = Assertion
  { statement :: Text
  , proof :: Text
  }
  deriving stock (Eq, Show)

label :: Text
label = "claim"

separator :: Text
separator = ":= by"

maxAssertions :: Int
maxAssertions = 3

available :: [Library] -> Text
available = \case
  [] -> "Use core Lean 4 only; nothing can be imported."
  libraries ->
    "These modules are already imported: "
      <> Text.intercalate ", " (map Library.toText libraries)
      <> ". Do not write import lines."

format :: [Library] -> [Text]
format libraries =
  [ "Each block is opened and closed by three backticks, whatever syntax the rest of the answer uses, and contains: the proposition, then a line that is exactly `"
      <> separator
      <> "`, then the tactics of its proof. For example:"
  , "```" <> label
  , "∀ n : Nat, n + 0 = n"
  , separator
  , "intro n"
  , "omega"
  , "```"
  , available libraries
      <> " Do not write the theorem keyword, a name, sorry, new declarations or commands."
  ]

inquiry :: [Library] -> Text
inquiry libraries =
  Text.intercalate
    "\n"
    ( [ "Your previous answer had no fenced code block labelled "
          <> label
          <> ". If that answer rests on a mathematical statement that can be stated and proved in Lean 4, reply now with only such blocks, at most "
          <> Text.pack (show maxAssertions)
          <> ", one per statement. If it does not, reply with exactly: none"
      ]
        <> format libraries
        <> ["Do not use tools or run commands, and do not repeat or revise the answer."]
    )

instruction :: [Library] -> Text
instruction libraries =
  Text.intercalate
    "\n"
    $ [ "When your answer rests on a mathematical statement that can be stated and proved in Lean 4, "
          <> "end the answer with at most "
          <> Text.pack (show maxAssertions)
          <> " fenced code blocks labelled "
          <> label
          <> ", one per statement. They are checked with Lean after you reply and the result is shown to the user. They do not count towards any length or format the user asks for."
      ]
      <> format libraries
      <> [ "Do not run Lean yourself. Leave the blocks out when the answer contains nothing of this kind; never add one for a statement you cannot prove."
         ]

split :: Text -> Maybe Assertion
split block = case break ((== separator) . Text.strip) (Text.lines block) of
  (stated, _ : argued) ->
    Just
      Assertion
        { statement = Text.intercalate "\n" stated
        , proof = Text.intercalate "\n" argued
        }
  (_, []) -> Nothing

assertions :: Text -> [Assertion]
assertions reply =
  take
    maxAssertions
    [ assertion
    | (name, body) <- Draft.fenced reply
    , name == label
    , Just assertion <- [split body]
    ]

unchecked :: Text -> Text -> VerificationActivity
unchecked statement reason = Activity.Unchecked {statement = Text.strip statement, reason}

examine :: Assertion -> Either VerificationActivity (Text, Inquiry)
examine assertion = case (Statement.admit assertion.statement, Proof.admit assertion.proof) of
  (Left reason, _) -> Left (unchecked assertion.statement reason)
  (_, Left reason) -> Left (unchecked assertion.statement reason)
  (Right statement, Right proof) ->
    Right (Statement.toText statement, Inquiry.Holds statement proof)

finding :: Text -> Report -> VerificationActivity
finding statement report = case Policy.judge report of
  Verdict.Verified {axioms} -> Activity.Checked {statement, axioms}
  Verdict.Rejected reason -> unchecked statement (Policy.explain reason)
