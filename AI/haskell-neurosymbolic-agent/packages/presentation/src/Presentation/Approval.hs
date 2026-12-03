module Presentation.Approval
  ( describe
  , reveal
  , decision
  , choice
  , questionLines
  , subject
  , prompt
  , verdict
  ) where

import Chat.Interaction qualified as Interaction
import Data.Char (isDigit, ord, toUpper)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Numeric (showHex)
import Text.Read (readMaybe)

isDeceptive :: Char -> Bool
isDeceptive character =
  character `elem` ['\x00ad', '\x061c', '\x180e', '\xfeff']
    || within '\x200b' '\x200f'
    || within '\x202a' '\x202e'
    || within '\x2060' '\x206f'
    || within '\xe0000' '\xe007f'
  where
    within low high = character >= low && character <= high

codePoint :: Char -> Text
codePoint character = "<U+" <> Text.justifyRight 4 '0' digits <> ">"
  where
    digits = Text.pack (map toUpper (showHex (ord character) ""))

reveal :: Text -> Text
reveal text
  | Text.any isDeceptive text = Text.concatMap shown text
  | otherwise = text
  where
    shown character
      | isDeceptive character = codePoint character
      | otherwise = Text.singleton character

optionalDetail :: Text -> Maybe Text -> [Text]
optionalDetail label = \case
  Just value -> ["  " <> label <> ": " <> reveal value]
  Nothing -> []

describe :: Interaction.Request -> [Text]
describe = \case
  Interaction.ToolPermission {tool, input} ->
    ["Tool request: " <> reveal tool, "  input: " <> reveal input]
  Interaction.CommandApproval {command, reason} ->
    ["Command request"] <> optionalDetail "command" command <> optionalDetail "reason" reason
  Interaction.FileChangeApproval {reason} ->
    "File change request" : optionalDetail "reason" reason
  Interaction.Questions questions ->
    ["The agent asks " <> Text.pack (show (length questions)) <> " question(s)"]
  Interaction.StatementApproval {claim, definitions, statement} ->
    ["Statement to prove", "  claim: " <> reveal claim]
      <> maybe
        []
        (section "definitions (the statement is about these, not your original code):")
        definitions
      <> section "statement:" statement
    where
      section title body = map (("  " <>) . reveal) (title : map ("  " <>) (Text.lines body))
  Interaction.PropertyApproval {claim, invocation, program} ->
    [ "Property test to run"
    , "  claim: " <> reveal claim
    , "  runs as you, without a sandbox: " <> reveal invocation
    , "  program:"
    ]
      <> map (("    " <>) . reveal) (Text.lines program)

decision :: Text -> Interaction.Response
decision answer = case Text.toLower (Text.strip answer) of
  "y" -> Interaction.Allow
  "yes" -> Interaction.Allow
  _ -> Interaction.Deny

optionAt :: [Text] -> Text -> Maybe Text
optionAt options text = do
  index <- position
  listToMaybe (drop (index - 1) options)
  where
    digits = Text.strip text
    position
      | not (Text.null digits) && Text.all isDigit digits =
          readMaybe (Text.unpack digits) >>= positive
      | otherwise = Nothing
    positive :: Int -> Maybe Int
    positive index
      | index >= 1 = Just index
      | otherwise = Nothing

numberedChoices :: [Text] -> Text -> Maybe [Text]
numberedChoices options answer = traverse (optionAt options) (Text.splitOn "," answer)

choice :: Interaction.Question -> Text -> [Text]
choice question answer
  | Text.null trimmed = []
  | otherwise = case numberedChoices question.options trimmed of
      Just picked@(_ : _) | question.multiSelect -> picked
      Just (first : _) -> [first]
      _ -> [trimmed]
  where
    trimmed = Text.strip answer

questionLines :: Interaction.Question -> [Text]
questionLines question =
  [reveal question.text]
    <> zipWith numbered [1 :: Int ..] question.options
    <> ["  (" <> hint <> ")"]
  where
    numbered index option = "  " <> Text.pack (show index) <> ". " <> reveal option
    hint
      | null question.options = "type an answer"
      | question.multiSelect = "pick numbers separated by commas, or type an answer"
      | otherwise = "pick a number, or type an answer"

subject :: Interaction.Request -> Text
subject = \case
  Interaction.ToolPermission {tool} -> "tool " <> reveal tool
  Interaction.CommandApproval {command = Just command} -> "command " <> reveal command
  Interaction.CommandApproval {command = Nothing} -> "a command"
  Interaction.FileChangeApproval {} -> "a file change"
  Interaction.Questions _ -> "the agent's questions"
  Interaction.StatementApproval {} -> "the statement"
  Interaction.PropertyApproval {} -> "the property test"

prompt :: Interaction.Request -> Text
prompt = \case
  Interaction.StatementApproval {definitions = Just _} ->
    "Do these definitions and this statement say what you meant? [y] yes  [n] no (Enter/Esc: no)"
  Interaction.StatementApproval {} ->
    "Does this statement say what you meant? [y] yes  [n] no (Enter/Esc: no)"
  Interaction.PropertyApproval {} ->
    "Does this test check what you meant, and is it safe to run? [y] run  [n] no (Enter/Esc: no)"
  _ -> "Allow this request once? [y] allow  [n] deny (Enter/Esc: deny)"

verdict :: Interaction.Request -> Interaction.Response -> Text
verdict request response = case (request, response) of
  (Interaction.StatementApproval {}, Interaction.Allow) -> "Confirmed"
  (Interaction.PropertyApproval {}, Interaction.Allow) -> "Confirmed"
  (_, Interaction.Allow) -> "Allowed"
  _ -> "Declined"
