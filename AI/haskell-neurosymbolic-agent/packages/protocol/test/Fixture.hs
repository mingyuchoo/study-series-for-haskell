module Fixture
  ( ok
  , checkError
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
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.JsonLine qualified as JsonLine
import Test.Tasty.HUnit (Assertion, assertEqual)

ok :: (HasCallStack) => Either Error a -> a
ok = either (error . Text.unpack . Error.toMessage) id

errorMessage :: Either Error a -> Text
errorMessage = either Error.toMessage (const "ok")

checkError :: String -> Error -> Either Error a -> Assertion
checkError label expected result =
  assertEqual label (Error.toMessage expected) (errorMessage result)

quoted :: Text -> Text
quoted = Text.replace "'" "\""

line :: Text -> ByteString
line = encodeUtf8 . quoted

parse :: (HasCallStack) => Text -> Value
parse = either error id . Aeson.eitherDecodeStrict . line

messages :: FilePath -> IO [Value]
messages name = do
  contents <- ByteString.readFile ("packages/protocol/test/fixtures/" <> name)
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
  Text.intercalate ":" [tool.id, fromMaybe "-" tool.name, showStatus tool.status]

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
