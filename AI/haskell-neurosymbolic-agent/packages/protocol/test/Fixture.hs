module Fixture
  ( ok
  , checkError
  , errorMessage
  , quoted
  , line
  , parse
  , messages
  , showText
  , showTool
  , showInteraction
  ) where

import Chat.Interaction qualified as Interaction
import Data.Aeson (Value)
import Data.Aeson qualified as Aeson
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import GHC.Stack (HasCallStack)
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.JsonLine qualified as JsonLine
import Testkit (checkError, errorMessage, ok)

quoted :: Text -> Text
quoted = Text.replace "'" "\""

line :: Text -> ByteString
line = encodeUtf8 . quoted

parse :: (HasCallStack) => Text -> Value
parse = either error id . Aeson.eitherDecodeStrict . line

messages :: FilePath -> IO [Value]
messages name = do
  contents <- ByteString.readFile ("test/fixtures/" <> name)
  pure (map (ok . JsonLine.decode) (filter (not . JsonLine.isBlank) (Char8.lines contents)))

showText :: (Show a) => a -> Text
showText = Text.pack . show

showStatus :: ToolActivity.Status -> Text
showStatus = \case
  ToolActivity.Pending -> "pending"
  ToolActivity.Running -> "running"
  ToolActivity.Completed -> "completed"
  ToolActivity.Failed -> "failed"

showTool :: ToolActivity -> Text
showTool tool =
  Text.intercalate
    ":"
    [tool.id, fromMaybe "-" tool.name, showStatus tool.status, showEffect tool.effect]

showEffect :: Maybe ToolActivity.Effect -> Text
showEffect = \case
  Nothing -> "-"
  Just ToolActivity.Inspects -> "inspects"
  Just ToolActivity.Unclear -> "unclear"
  Just (ToolActivity.Edits paths) -> "edits[" <> Text.intercalate "," paths <> "]"

showQuestion :: Interaction.Question -> Text
showQuestion question =
  question.id
    <> "?["
    <> Text.intercalate "|" question.options
    <> "]"
    <> suffix
  where
    suffix
      | question.multiSelect = "*"
      | otherwise = ""

showInteraction :: Interaction.Request -> Text
showInteraction = \case
  Interaction.ToolPermission {tool, input} -> "tool " <> tool <> " " <> input
  Interaction.CommandApproval {command, reason} ->
    "command " <> fromMaybe "-" command <> " (" <> fromMaybe "-" reason <> ")"
  Interaction.FileChangeApproval {reason} -> "file change " <> fromMaybe "-" reason
  Interaction.Questions questions ->
    "questions " <> Text.intercalate ", " (map showQuestion questions)
  Interaction.StatementApproval {claim, statement} -> "statement " <> claim <> " ⊢ " <> statement
  Interaction.PropertyApproval {claim, invocation} -> "property " <> claim <> " via " <> invocation
