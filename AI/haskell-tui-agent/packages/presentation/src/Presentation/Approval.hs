module Presentation.Approval
  ( describe
  , decision
  , choice
  , questionLines
  , subject
  ) where

import Chat.Interaction qualified as Interaction
import Data.Char (isDigit)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Text.Read (readMaybe)

optionalDetail :: Text -> Maybe Text -> [Text]
optionalDetail label = \case
  Just value -> ["  " <> label <> ": " <> value]
  Nothing -> []

describe :: Interaction.Request -> [Text]
describe = \case
  Interaction.ToolPermission {tool, input} -> ["Tool request: " <> tool, "  input: " <> input]
  Interaction.CommandApproval {command, reason} ->
    ["Command request"] <> optionalDetail "command" command <> optionalDetail "reason" reason
  Interaction.FileChangeApproval {reason} ->
    "File change request" : optionalDetail "reason" reason
  Interaction.Questions questions ->
    ["The agent asks " <> Text.pack (show (length questions)) <> " question(s)"]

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
          readMaybe (Text.unpack digits) >>= \index -> if index >= 1 then Just index else Nothing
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
  [question.text]
    <> zipWith numbered [1 :: Int ..] question.options
    <> ["  (" <> hint <> ")"]
  where
    numbered index option = "  " <> Text.pack (show index) <> ". " <> option
    hint
      | null question.options = "type an answer"
      | question.multiSelect = "pick numbers separated by commas, or type an answer"
      | otherwise = "pick a number, or type an answer"

subject :: Interaction.Request -> Text
subject = \case
  Interaction.ToolPermission {tool} -> "tool " <> tool
  Interaction.CommandApproval {command = Just command} -> "command " <> command
  Interaction.CommandApproval {command = Nothing} -> "a command"
  Interaction.FileChangeApproval {} -> "a file change"
  Interaction.Questions _ -> "the agent's questions"
