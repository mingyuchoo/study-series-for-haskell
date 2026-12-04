module Presentation.Console
  ( run
  , output
  , finished
  , toggle
  , scrolled
  , openShell
  , closed
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Presentation.Model
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Presentation.Transcript qualified as Transcript

withPane :: Model -> (Pane -> Pane) -> Model
withPane model change = model {pane = change <$> model.pane}

run :: Model -> Text -> (Model, [Action])
run model command =
  begin
    (reflow model {pane = Just (Pane.start command)})
    ("Running " <> command)
    [RunShell command]

output :: Model -> Text -> Model
output model line = withPane model (Pane.append line)

ended :: Model -> Pane.Status -> Model
ended model status = withPane model (Pane.finish status)

label :: Model -> Text -> Text
label model outcome = "! " <> maybe "" (.command) model.pane <> " · " <> outcome

finished :: Model -> Either Error Int -> Model
finished model = \case
  Right 0 -> notice (ended model (Pane.Exited 0)) (label model "exit 0")
  Right code ->
    push
      failed {briefing = model.pane >>= Pane.report . Pane.finish (Pane.Exited code)}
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

scrolled :: Model -> Int -> Model
scrolled model pages = withPane model (Pane.scroll (pages * step))
  where
    step = max 1 (snd model.size `div` 3)

openShell :: Model -> (Model, [Action])
openShell model = (model, [OpenShell])

closed :: Model -> Either Error Int -> Model
closed model = \case
  Right _ -> notice model "Back from the shell."
  Left reason -> reportError model reason
