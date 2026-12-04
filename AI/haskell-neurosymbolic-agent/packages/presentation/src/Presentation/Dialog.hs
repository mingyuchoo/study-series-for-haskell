module Presentation.Dialog
  ( dialogView
  , dialogOverflows
  , closeDialog
  , cancelDialog
  , answerQuestion
  , scrollDialog
  , scrollDialogLines
  , permissionKey
  , asked
  , arm
  ) where

import Chat.Interaction qualified as Interaction
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Input.Events (Key (..), Modifier)
import Presentation.Approval qualified as Approval
import Presentation.Composer qualified as Composer
import Presentation.Editor qualified as Editor
import Presentation.Model
import Presentation.Transcript qualified as Transcript

dialogCapacity :: Model -> Int
dialogCapacity model = max 1 (snd model.size - 6)

dialogBody :: Model -> Dialog -> [Text]
dialogBody model current = concatMap (Transcript.wrapPlain (layoutWidth model.size)) described
  where
    described = case current of
      Permission request -> Approval.describe request
      Questions {remaining = question : _} -> Approval.questionLines question
      Questions {remaining = []} -> []

dialogExcess :: Model -> Pending -> Int
dialogExcess model pending = length (dialogBody model pending.dialog) - dialogCapacity model

dialogOffset :: Model -> Pending -> Int
dialogOffset model pending = max 0 (min pending.offset (dialogExcess model pending))

dialogHidden :: Model -> Pending -> Int
dialogHidden model pending = max 0 (dialogExcess model pending - dialogOffset model pending)

dialogOverflows :: Model -> Pending -> Bool
dialogOverflows model pending = dialogExcess model pending > 0

dialogFooter :: Pending -> Int -> Text
dialogFooter pending hidden = case pending.dialog of
  Permission request
    | not pending.armed -> "Read the request; keys are accepted in a moment"
    | hidden > 0 -> more <> " to read all of it before allowing. [n] deny"
    | otherwise -> Approval.prompt request
  Questions {}
    | hidden > 0 -> more <> ". Type an answer and press Enter (Esc: cancel)"
    | otherwise -> "Type an answer and press Enter (Esc: cancel)"
  where
    more = Text.pack (show hidden) <> " more line(s) below: PgDn"

dialogView :: Model -> Maybe DialogView
dialogView model = shown <$> pendingOf model
  where
    shown pending =
      DialogView
        { rows =
            take (dialogCapacity model) $
              drop (dialogOffset model pending) (dialogBody model pending.dialog)
        , footer = dialogFooter pending (dialogHidden model pending)
        }

closeDialog :: Model -> Model
closeDialog model = case model.phase of
  Working {activity = current, pending = Just waiting} ->
    (composed model (Composer.put waiting.draft))
      { phase = Working {activity = current, pending = Nothing}
      }
  _ -> model

withPending :: Model -> Pending -> Model
withPending model next = case model.phase of
  Working {activity = current, pending = Just _} ->
    model {phase = Working {activity = current, pending = Just next}}
  _ -> model

withDialog :: Model -> Dialog -> Model
withDialog model next =
  maybe
    model
    (\current -> withPending model current {dialog = next, offset = 0})
    (pendingOf model)

respond :: Model -> Interaction.Response -> Text -> (Model, [Action])
respond model response summary = (notice (closeDialog model) summary, [Respond response])

answerPermission
  :: Model -> Interaction.Request -> Interaction.Response -> (Model, [Action])
answerPermission model request response =
  respond
    model
    response
    (Approval.verdict request response <> " " <> Approval.subject request)

cancelDialog :: Model -> Dialog -> (Model, [Action])
cancelDialog model = \case
  Permission request -> answerPermission model request Interaction.Deny
  Questions {} -> respond model Interaction.Cancelled "Cancelled the agent's questions"

answerQuestion :: Model -> [Interaction.Question] -> [(Text, [Text])] -> (Model, [Action])
answerQuestion model remaining answers = case remaining of
  [] -> (model, [])
  question : rest -> case rest of
    [] ->
      respond model (Interaction.Answers (reverse collected)) "Answered the agent's questions"
    _ ->
      ( withDialog
          (composed model (Composer.put Editor.empty))
          Questions {remaining = rest, answers = collected}
      , []
      )
    where
      collected =
        (question.id, Approval.choice question (Editor.contents model.composer.editor)) : answers

scrollDialog :: Model -> Pending -> Int -> Model
scrollDialog model pending pages = scrollDialogLines model pending (pages * dialogCapacity model)

scrollDialogLines :: Model -> Pending -> Int -> Model
scrollDialogLines model pending rows =
  withPending model pending {offset = max 0 (min (dialogExcess model pending) moved)}
  where
    moved = dialogOffset model pending + rows

permissionKey :: Model -> Interaction.Request -> Key -> [Modifier] -> (Model, [Action])
permissionKey model request pressed modifiers = case (pendingOf model, pressed) of
  (Just pending, _) | not pending.armed -> (model, [])
  (Just pending, KChar character)
    | null modifiers && character `elem` ['y', 'Y'] && dialogHidden model pending == 0 ->
        answerPermission model request Interaction.Allow
    | null modifiers && character `elem` ['n', 'N'] ->
        answerPermission model request Interaction.Deny
  (_, KEnter) -> answerPermission model request Interaction.Deny
  (_, KEsc) -> answerPermission model request Interaction.Deny
  _ -> (model, [])

dialogOf :: Interaction.Request -> Dialog
dialogOf = \case
  Interaction.Questions remaining -> Questions {remaining, answers = []}
  request -> Permission request

asked :: Model -> Interaction.Request -> (Model, [Action])
asked model request =
  ( (composed model (Composer.put Editor.empty))
      { asks = serial
      , phase =
          Working
            { activity = fromMaybe "Answering the agent" (activity model)
            , pending =
                Just
                  Pending
                    { dialog = dialogOf request
                    , draft = model.composer.editor
                    , serial
                    , armed = False
                    , offset = 0
                    }
            }
      }
  , [Arm serial]
  )
  where
    serial = model.asks + 1

arm :: Model -> Int -> Model
arm model serial = case pendingOf model of
  Just pending | pending.serial == serial -> withPending model pending {armed = True}
  _ -> model
