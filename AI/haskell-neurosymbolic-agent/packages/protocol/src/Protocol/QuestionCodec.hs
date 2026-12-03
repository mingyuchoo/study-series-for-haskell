module Protocol.QuestionCodec
  ( Identity (..)
  , decode
  ) where

import Chat.Interaction (Question (Question))
import Chat.Interaction qualified as Interaction
import Data.Aeson (Value)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.JsonAccess qualified as Json

data Identity = QuestionText | IdField
  deriving stock (Eq, Show)

optionLabels :: Value -> [Text]
optionLabels json =
  mapMaybe
    (Json.string . Json.member "label")
    (Json.items (Json.member "options" json))

identifier :: Identity -> Text -> Value -> Either Error Text
identifier identity text json = case identity of
  QuestionText -> Right text
  IdField ->
    maybe (Error.violation "Question ID missing") Right (Json.string (Json.member "id" json))

decodeQuestion :: Identity -> Value -> Either Error Question
decodeQuestion identity json = case Json.string (Json.member "question" json) of
  Nothing -> Error.violation "Question text missing"
  Just text -> do
    key <- identifier identity text json
    pure
      Question
        { id = key
        , text
        , options = optionLabels json
        , multiSelect =
            identity == QuestionText && Json.bool (Json.member "multiSelect" json) == Just True
        }

decode :: Identity -> Value -> Either Error [Question]
decode identity json = case Json.list json of
  Nothing -> Error.violation "Runtime supplied invalid questions"
  Just values -> traverse (decodeQuestion identity) values >>= Interaction.validateQuestions
