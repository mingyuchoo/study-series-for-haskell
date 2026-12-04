module Presentation.App
  ( Auth (..)
  , Dialog (..)
  , Pending (..)
  , DialogView (..)
  , Phase (..)
  , Reply (..)
  , Focus (..)
  , Chord (..)
  , remembered
  , area
  , Model (..)
  , Composer (..)
  , Inspection (..)
  , Message (..)
  , Action (..)
  , start
  , update
  , authOf
  , activity
  , dialog
  , dialogView
  , busy
  , entries
  ) where

import Chat.Completion (Completion)
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Prompt qualified as Prompt
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.Checks qualified as Checks
import Presentation.Composer qualified as Composer
import Presentation.Console qualified as Console
import Presentation.Dialog (dialogView)
import Presentation.Dialog qualified as Dialog
import Presentation.Execute qualified as Execute
import Presentation.Input qualified as Input
import Presentation.Inspection qualified as Inspection
import Presentation.Layout qualified as Layout
import Presentation.Model
import Presentation.Pane qualified as Pane
import Presentation.Render qualified as Render
import Presentation.ToolNames qualified as ToolNames
import Presentation.Transcript qualified as Transcript
import Reasoning.Claim qualified as Claim
import Reasoning.Repair qualified as Repair

start :: Provider -> Text -> Layout.Map -> (Int, Int) -> (Model, [Action])
start provider directory layoutMap size =
  ( Model
      { provider
      , directory
      , conversation = Conversation.start Nothing provider Prompt.defaultOptions
      , auth = map (,Unknown) Provider.all
      , transcript =
          foldl
            Layout.push
            (Layout.empty (layoutWidth size))
            [Transcript.Notice greeting, Transcript.Notice (workingIn directory)]
      , layoutMap
      , pane = Nothing
      , opening = Pane.Automatic
      , focus = OnInput
      , chord = NoChord
      , reply = Silent
      , names = ToolNames.empty
      , composer = Composer.initial
      , inspection = Inspection.initial
      , phase = Working {activity = "Checking sign-in status", pending = Nothing}
      , asks = 0
      , scroll = 0
      , size
      }
  , [CheckStatus Provider.all, LoadHistory provider]
  )

appendText :: Model -> Text -> Model
appendText model delta = case extended of
  Just transcript -> model {transcript}
  Nothing ->
    model
      { transcript =
          Layout.push model.transcript (Transcript.Assistant (options model).replyFormat delta)
      , reply = Streaming
      }
  where
    extended
      | model.reply == Streaming = Layout.extendAssistant model.transcript delta
      | otherwise = Nothing

showTool :: Model -> ToolActivity -> Model
showTool model reported = case Layout.replaceTool closed.transcript resolved.id line of
  Just transcript -> Console.agentRan closed {transcript} ran
  Nothing -> Console.agentRan (push closed Transcript.Tool {id = resolved.id, line}) ran
  where
    (names, resolved) = ToolNames.resolve model.names reported
    line = Render.tool resolved
    ran = resolved {ToolActivity.output = reported.output}
    closed =
      (inspected model (Inspection.noted altering edited))
        { names
        , reply = closeReply model.reply
        }
    finished = reported.status == ToolActivity.Completed
    altering
      | finished && ToolActivity.alters resolved = Inspection.Altered
      | otherwise = Inspection.Unaltered
    edited
      | finished = ToolActivity.edited resolved
      | otherwise = []

agentEvent :: Model -> Event -> Model
agentEvent model = \case
  Event.Text "" -> model
  Event.Text delta -> appendText model delta
  Event.Tool reported -> showTool model reported
  Event.Status message -> notice model message
  event@Event.Authorization {} -> maybe model (notice model) (Render.event event)
  Event.Verification reported -> Checks.verificationEvent model reported
  Event.Session _ -> model

authResult :: Model -> Provider -> Either Error AuthStatus -> Model
authResult model provider = \case
  Right status ->
    notice
      (setAuth model provider (signedIn status))
      (Render.authStatus provider status)
  Left Error.Cancelled -> notice model "Cancelled."
  Left reason -> failure (setAuth model provider Unavailable) reason
  where
    signedIn status
      | status.authenticated = SignedIn status
      | otherwise = SignedOut

turnFinished :: Model -> Either Error (Conversation, Completion) -> Model
turnFinished model = \case
  Right (conversation, completion)
    | Inspection.owes model.inspection == Inspection.CheckDue -> listed shown
    | otherwise -> Checks.repaired shown Repair.Stalled
    where
      streamed = model.reply /= Silent
      answered =
        (inspected model Inspection.answered)
          { conversation
          , reply = closeReply model.reply
          }
      shown
        | streamed || Text.null completion.text = answered
        | otherwise =
            push answered (Transcript.Assistant (options model).replyFormat completion.text)
      listed current = case model.inspection.changed of
        [] -> current
        paths -> notice current ("Files changed in this turn: " <> Render.files paths)
  Left reason ->
    reportError
      (inspected (halted model) Inspection.rested) {reply = closeReply model.reply}
      reason

resized :: Model -> (Int, Int) -> Model
resized model size = reflow model {size}

update :: Model -> Message -> (Model, [Action])
update model = \case
  Key pressed modifiers -> Input.key model pressed modifiers
  Pasted text -> (Input.pasted model text, [])
  Wheel rows place -> (Input.wheel model rows place, [])
  HistoryLoaded provider items
    | provider == model.provider -> (composed model (Composer.loaded items), [])
    | otherwise -> (model, [])
  HistoryFailed reason -> (failure model reason, [])
  Resized columns rows -> (resized model (columns, rows), [])
  AgentEvent event -> (agentEvent model event, [])
  Asked request -> Dialog.asked model request
  Armed serial -> (Dialog.arm model serial, [])
  StatusChecked provider result -> (authResult model provider result, [])
  SignInFinished provider result -> (authResult model provider result, [])
  SignOutFinished provider (Right ()) ->
    (notice (setAuth model provider SignedOut) (Render.signedOut provider), [])
  SignOutFinished _ (Left reason) -> (reportError model reason, [])
  ModelsListed provider (Right models) ->
    ( pushAll model $
        Transcript.Notice ("Models for " <> Provider.displayName provider <> ":")
          : map (\line -> Transcript.Notice ("  " <> line)) (Render.models models)
    , []
    )
  ModelsListed _ (Left reason) -> (reportError model reason, [])
  TurnFinished result -> (turnFinished model result, [])
  VerificationFinished result -> (Checks.verificationFinished model result, [])
  CheckFinished result -> (either (reportError (halted model)) (const model) result, [])
  PropertyFinished result -> (Checks.propertyFinished model result, [])
  DirectoryChanged result -> (Execute.directoryChanged model result, [])
  DirectoryCompleted partial names -> (Input.completed model partial names, [])
  ShellOutput line -> (Console.output model line, [])
  ShellFinished result -> (Console.finished model result, [])
  ShellClosed result -> (Console.closed model result, [])
  Finished -> case (model.inspection.due, model.inspection.check, model.inspection.mend) of
    (Inspection.CheckDue, Just command, _) ->
      begin
        (inspected settled Inspection.settled)
        "Running the project check"
        [RunCheck command]
    (_, Just command, Just (attempt, limit)) -> Checks.mended settled command attempt limit
    _ -> ((inspected (halted settled) Inspection.settled) {phase = Idle}, [])
    where
      closed = Dialog.closeDialog model
      settled = closed {reply = closeReply closed.reply}

remembered :: Action -> Maybe (Conversation, Text)
remembered = \case
  SendTurn conversation text _ _ -> Just (conversation, text)
  TestProperty conversation _ claim -> Just (conversation, "/property " <> Claim.toText claim)
  VerifyClaim conversation claim -> Just (conversation, "/prove " <> Claim.toText claim)
  _ -> Nothing
