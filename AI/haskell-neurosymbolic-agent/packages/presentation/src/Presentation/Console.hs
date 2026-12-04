module Presentation.Console
  ( run
  , output
  , finished
  , toggle
  , setOpening
  , scrolled
  , scrolledLines
  , followed
  , openShell
  , closed
  , agentRan
  ) where

import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.Inspection qualified as Inspection
import Presentation.Model
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Presentation.Transcript qualified as Transcript

withPane :: Model -> (Pane -> Pane) -> Model
withPane model change = model {pane = change <$> model.pane}

run :: Model -> Text -> (Model, [Action])
run model command =
  begin
    (reflow model {pane = Just (Pane.start command model.pane)})
    ("Running " <> command)
    [RunShell command]

output :: Model -> Text -> Model
output model line = withPane model (Pane.append line)

ended :: Model -> Pane.Status -> Model
ended model status = withPane model (Pane.finish status)

label :: Model -> Text -> Text
label model outcome = "! " <> maybe "" (.command) (model.pane >>= Pane.current) <> " · " <> outcome

finished :: Model -> Either Error Int -> Model
finished model = \case
  Right 0 -> notice (ended model (Pane.Exited 0)) (label model "exit 0")
  Right code ->
    push
      (inspected failed (Inspection.briefed (failed.pane >>= Pane.current >>= Pane.report)))
      ( Transcript.Failure
          ( label model ("exit " <> Text.pack (show code))
              <> " · the end of its output goes with your next message"
          )
      )
    where
      failed = ended model (Pane.Exited code)
  Left Error.Cancelled -> notice (ended model (Pane.Stopped "cancelled")) (label model "cancelled")
  Left Error.TimedOut ->
    push
      (ended model (Pane.Stopped "timed out"))
      (Transcript.Failure (label model "timed out"))
  Left reason -> failure (ended model (Pane.Stopped "failed")) reason

toggle :: Model -> Model
toggle model = case model.pane of
  Nothing -> notice model "Nothing has been run yet; use !COMMAND."
  Just _ -> reflow (withPane model Pane.toggle)

fitted :: Model -> Model -> Model
fitted before after
  | Pane.split before.size before.pane == Pane.split after.size after.pane = after
  | otherwise = reflow after

setOpening :: Model -> Pane.Opening -> Model
setOpening model = \case
  Pane.Automatic -> notice model {opening = Pane.Automatic} "Pane: opens when a command runs."
  Pane.Manual ->
    notice
      (fitted model model {opening = Pane.Manual, pane = Pane.hide <$> model.pane})
      "Pane: stays closed until you open it with /pane or run !COMMAND."

scrolled :: Model -> Int -> Model
scrolled model pages = withPane model (Pane.bounded (paneRows model) . Pane.scroll (pages * step))
  where
    step = max 1 (snd model.size `div` 3)

agentRan :: Model -> ToolActivity -> Model
agentRan model tool = case tool.command of
  Nothing -> model
  Just command
    | isNothing model.pane && model.opening == Pane.Manual ->
        notice recorded "Commands the agent runs are kept in the terminal pane; /pane shows it."
    | otherwise -> recorded
    where
      recorded = fitted model model {pane = Just (settle (known command))}
  where
    key = tool.id
    started = any (\entry -> entry.origin == Pane.Agent key) (maybe [] (.runs) model.pane)
    known command = case model.pane of
      Just pane | started -> pane
      _ -> opened (Pane.begin (Pane.Agent key) command model.pane)
    opened = case model.opening of
      Pane.Automatic -> Pane.reveal
      Pane.Manual -> Prelude.id
    whole = case tool.output of
      Just (ToolActivity.Whole printed) -> Just (Text.lines printed)
      _ -> Nothing
    ending fallback = maybe fallback Pane.Exited tool.exit
    settle = case (tool.status, tool.output) of
      (ToolActivity.Completed, _) -> Pane.record key (ending Pane.Done) whole
      (ToolActivity.Failed, _) -> Pane.record key (ending Pane.Failed) whole
      (_, Just (ToolActivity.Piece piece)) -> Pane.feed key piece
      _ -> Prelude.id

scrolledLines :: Model -> Int -> Model
scrolledLines model rows = withPane model (Pane.bounded (paneRows model) . Pane.scroll rows)

paneRows :: Model -> Int
paneRows model = case Pane.split model.size model.pane of
  Pane.Below rows -> max 1 (Pane.beneath height rows - 1)
  _ -> max 1 (height - 1)
  where
    height = snd model.size - 3

followed :: Model -> Model
followed model = withPane model (\pane -> pane {Pane.offset = 0})

openShell :: Model -> (Model, [Action])
openShell model = (model, [OpenShell])

closed :: Model -> Either Error Int -> Model
closed model = \case
  Right _ -> notice model "Back from the shell."
  Left reason -> reportError model reason
