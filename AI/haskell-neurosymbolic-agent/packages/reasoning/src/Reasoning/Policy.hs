module Reasoning.Policy
  ( Objection (..)
  , allowedAxioms
  , forbiddenWords
  , definitionWords
  , maxDefinitionsBytes
  , examineWith
  , maxClaimBytes
  , maxStatementBytes
  , maxProofBytes
  , formalizationAttempts
  , proofAttempts
  , maxFeedbackDiagnostics
  , maxFeedbackBytes
  , forbidden
  , examine
  , describe
  , clip
  , tidy
  , screen
  , judge
  , feedback
  , explain
  ) where

import Data.Char (isAlpha, isAlphaNum, ord)
import Data.List (nub, sort)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Reasoning.Diagnostic (Diagnostic)
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Report (Report)
import Reasoning.Report qualified as Report
import Reasoning.Verdict (Reason, Verdict)
import Reasoning.Verdict qualified as Verdict

data Objection
  = Blank
  | Oversized Int
  | Unprintable
  | Forbidden [Text]
  deriving stock (Eq, Show)

allowedAxioms :: [Text]
allowedAxioms = ["propext", "Classical.choice", "Quot.sound"]

placeholderAxiom :: Text
placeholderAxiom = "sorryAx"

forbiddenWords :: [Text]
forbiddenWords =
  [ "sorry"
  , "admit"
  , "native_decide"
  , "axiom"
  , "import"
  , "run_cmd"
  , "run_tac"
  , "run_elab"
  , "run_meta"
  , "by_elab"
  , "unsafe"
  , "partial"
  , "extern"
  , "implemented_by"
  , "initialize"
  , "builtin_initialize"
  , "macro"
  , "macro_rules"
  , "syntax"
  , "declare_syntax_cat"
  , "elab"
  , "elab_rules"
  , "notation"
  , "infix"
  , "infixl"
  , "infixr"
  , "prefix"
  , "postfix"
  , "theorem"
  , "lemma"
  , "def"
  , "abbrev"
  , "instance"
  , "structure"
  , "inductive"
  , "class"
  , "opaque"
  , "example"
  , "mutual"
  , "deriving"
  , "namespace"
  , "section"
  , "end"
  , "export"
  , "variable"
  , "universe"
  , "noncomputable"
  , "set_option"
  , "attribute"
  ]

definitionWords :: [Text]
definitionWords =
  [ "def"
  , "abbrev"
  , "instance"
  , "structure"
  , "inductive"
  , "class"
  , "deriving"
  , "mutual"
  , "end"
  ]

blockComment :: Text
blockComment = "/-"

commandMark :: Text
commandMark = "#<command>"

maxClaimBytes :: Int
maxClaimBytes = 4 * 1024

maxStatementBytes :: Int
maxStatementBytes = 4 * 1024

maxDefinitionsBytes :: Int
maxDefinitionsBytes = 16 * 1024

maxProofBytes :: Int
maxProofBytes = 64 * 1024

{-@ formalizationAttempts :: {v:Int | v == 2} @-}
formalizationAttempts :: Int
formalizationAttempts = 2

{-@ proofAttempts :: {v:Int | v == 3} @-}
proofAttempts :: Int
proofAttempts = 3

maxFeedbackDiagnostics :: Int
maxFeedbackDiagnostics = 8

maxFeedbackBytes :: Int
maxFeedbackBytes = 4 * 1024

isWordCharacter :: Char -> Bool
isWordCharacter character = isAlphaNum character || character `elem` ['_', '\'', '.']

wordsOf :: Text -> [Text]
wordsOf = concatMap (Text.splitOn ".") . Text.split (not . isWordCharacter)

hasCommand :: Text -> Bool
hasCommand text =
  any
    (\(mark, next) -> mark == '#' && (isAlpha next || next == '_'))
    (Text.zip text (Text.drop 1 text))

forbidden :: [Text] -> Text -> [Text]
forbidden = forbiddenExcept []

forbiddenExcept :: [Text] -> [Text] -> Text -> [Text]
forbiddenExcept permitted marks text =
  sort (nub (filter refused (wordsOf text)))
    <> filter (`Text.isInfixOf` text) (blockComment : marks)
    <> [commandMark | hasCommand text]
  where
    refused word = word `elem` forbiddenWords && word `notElem` permitted

isUnprintable :: Char -> Bool
isUnprintable character =
  (character < ' ' && character `notElem` ['\n', '\t']) || character == '\DEL'

examine :: Int -> [Text] -> Text -> Either Objection Text
examine = examineWith []

examineWith :: [Text] -> Int -> [Text] -> Text -> Either Objection Text
examineWith permitted limit marks text
  | Text.null (Text.strip cleaned) = Left Blank
  | lengthWord8 cleaned > limit = Left (Oversized limit)
  | Text.any isUnprintable cleaned = Left Unprintable
  | not (null found) = Left (Forbidden found)
  | otherwise = Right cleaned
  where
    cleaned = Text.filter (/= '\r') text
    found = forbiddenExcept permitted marks cleaned

describe :: Objection -> Text
describe = \case
  Blank -> "The Lean code block was empty."
  Oversized limit ->
    "The Lean code block was longer than " <> Text.pack (show limit) <> " bytes."
  Unprintable -> "The Lean code block contained control characters."
  Forbidden found ->
    "The Lean code block used text that is not allowed here: "
      <> Text.intercalate ", " found

{-@ width :: Char -> {v:Int | 1 <= v && v <= 4} @-}
width :: Char -> Int
width character
  | code < 0x80 = 1
  | code < 0x800 = 2
  | code < 0x10000 = 3
  | otherwise = 4
  where
    code = ord character

tidy :: Text -> Text
tidy = Text.intercalate "\n" . dropWhile (Text.null . Text.strip) . Text.lines . Text.stripEnd

clip :: Int -> Text -> Text
clip limit text
  | lengthWord8 text <= limit = text
  | otherwise = Text.take (fitting 0 0 (Text.unpack text)) text
  where
    fitting count used = \case
      character : rest
        | used + width character <= limit ->
            fitting (count + 1 :: Int) (used + width character) rest
      _ -> count

screen :: Report -> [Diagnostic]
screen = Report.failures

judge :: Report -> Verdict
judge report = case (Report.failures report, report.axioms) of
  (failures@(_ : _), _) -> Verdict.Rejected (Verdict.Errors failures)
  ([], Nothing) -> Verdict.Rejected Verdict.Unconfirmed
  ([], Just axioms)
    | placeholderAxiom `elem` axioms -> Verdict.Rejected Verdict.Incomplete
    | unapproved@(_ : _) <- filter (`notElem` allowedAxioms) axioms ->
        Verdict.Rejected (Verdict.ForeignAxioms unapproved)
    | otherwise -> Verdict.Verified {axioms}

feedback :: [Diagnostic] -> Text
feedback =
  clip maxFeedbackBytes
    . Text.intercalate "\n"
    . map Diagnostic.render
    . take maxFeedbackDiagnostics

explain :: Reason -> Text
explain = \case
  Verdict.Errors failures -> feedback failures
  Verdict.Incomplete -> "The proof is incomplete: it depends on sorryAx."
  Verdict.ForeignAxioms unapproved ->
    "The proof depends on axioms that are not allowed: " <> Text.intercalate ", " unapproved
  Verdict.Unconfirmed ->
    "Lean did not report the axioms of the theorem, so the proof was not confirmed."
