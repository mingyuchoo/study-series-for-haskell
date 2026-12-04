module Presentation.Model
  ( Auth (..)
  , Dialog (..)
  , Pending (..)
  , DialogView (..)
  , Phase (..)
  , Reply (..)
  , Focus (..)
  , Chord (..)
  , paned
  , area
  , Model (..)
  , Composer (..)
  , Inspection (..)
  , Message (..)
  , Action (..)
  , greeting
  , layoutWidth
  , transcriptWidth
  , bodyHeight
  , overPane
  , reflow
  , workingIn
  , activity
  , dialog
  , pendingOf
  , busy
  , closeReply
  , entries
  , authOf
  , setAuth
  , push
  , pushAll
  , notice
  , failure
  , busyNotice
  , begin
  , options
  , withOptions
  , halted
  , inspected
  , composed
  , reportError
  ) where

import Chat.Completion (Completion)
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt qualified as Prompt
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Graphics.Vty.Input.Events (Key (..), Modifier)
import Identity.AuthStatus (AuthStatus)
import Identity.Model qualified as Identity
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Provider (Provider)
import Presentation.AppInfo qualified as AppInfo
import Presentation.Command (Checking)
import Presentation.Composer (Composer (..))
import Presentation.Editor (Editor)
import Presentation.Inspection (Inspection (..))
import Presentation.Inspection qualified as Inspection
import Presentation.Layout (Layout)
import Presentation.Layout qualified as Layout
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Presentation.Render qualified as Render
import Presentation.ToolNames (ToolNames)
import Presentation.Transcript qualified as Transcript
import Reasoning.Claim (Claim)
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.PropertyTest qualified as PropertyTest
import Reasoning.Verification (Outcome)

data Auth
  = Unknown
  | SignedIn AuthStatus
  | SignedOut
  | Unavailable
  deriving stock (Eq, Show)

data Dialog
  = Permission Interaction.Request
  | Questions {remaining :: [Interaction.Question], answers :: [(Text, [Text])]}
  deriving stock (Eq, Show)

data Pending = Pending
  { dialog :: Dialog
  , draft :: Editor
  , serial :: Int
  , armed :: Bool
  , offset :: Int
  }
  deriving stock (Eq, Show)

data DialogView = DialogView
  { rows :: [Text]
  , footer :: Text
  }
  deriving stock (Eq, Show)

data Phase
  = Idle
  | Working {activity :: Text, pending :: Maybe Pending}
  deriving stock (Eq, Show)

data Focus = OnInput | OnConversation | OnPane
  deriving stock (Eq, Show)

data Chord = NoChord | ControlX | MetaNext
  deriving stock (Eq, Show)

data Reply = Silent | Streaming | Interrupted
  deriving stock (Eq, Show)

data Model = Model
  { provider :: Provider
  , directory :: Text
  , conversation :: Conversation
  , auth :: [(Provider, Auth)]
  , transcript :: Layout
  , layoutMap :: Layout.Map
  , pane :: Maybe Pane
  , opening :: Pane.Opening
  , focus :: Focus
  , chord :: Chord
  , reply :: Reply
  , names :: ToolNames
  , composer :: Composer
  , inspection :: Inspection
  , phase :: Phase
  , asks :: Int
  , scroll :: Int
  , size :: (Int, Int)
  }

data Message
  = Key Key [Modifier]
  | Pasted Text
  | Wheel Int (Int, Int)
  | HistoryLoaded Provider [Text]
  | HistoryFailed Error
  | Resized Int Int
  | AgentEvent Event
  | Asked Interaction.Request
  | Armed Int
  | StatusChecked Provider (Either Error AuthStatus)
  | SignInFinished Provider (Either Error AuthStatus)
  | SignOutFinished Provider (Either Error ())
  | ModelsListed Provider (Either Error [Identity.Model])
  | TurnFinished (Either Error (Conversation, Completion))
  | VerificationFinished (Either Error (Conversation, Outcome))
  | CheckFinished (Either Error ())
  | PropertyFinished (Either Error Conversation)
  | DirectoryChanged (Either Error Text)
  | DirectoryCompleted Text [Text]
  | ShellOutput Text
  | ShellFinished (Either Error Int)
  | ShellClosed (Either Error Int)
  | Finished
  deriving stock (Eq, Show)

data Action
  = CheckStatus [Provider]
  | LoadHistory Provider
  | SignIn Provider Bool
  | SignOut Provider
  | ListModels Provider
  | SendTurn Conversation Text (Maybe Text) Checking
  | SendRepair Conversation Text Checking
  | RunCheck ProjectCheck.Command
  | TestProperty Conversation PropertyTest.Runner Claim
  | VerifyClaim Conversation Claim
  | ChangeDirectory Text
  | CompleteDirectory Text
  | RunShell Text
  | OpenShell
  | Respond Interaction.Response
  | Arm Int
  | Cancel
  | Quit
  deriving stock (Eq, Show)

greeting :: Text
greeting = AppInfo.name <> " " <> AppInfo.version <> " · type /help for commands"

layoutWidth :: (Int, Int) -> Int
layoutWidth (columns, _) = max 10 columns

transcriptWidth :: Model -> Int
transcriptWidth model = case Pane.split model.size model.pane of
  Pane.Side columns -> max 10 (fst model.size - columns - 1)
  _ -> layoutWidth model.size

paned :: Model -> Bool
paned model = Pane.split model.size model.pane /= Pane.Whole

area :: Model -> Focus
area model = case (dialog model, model.focus) of
  (Just _, _) -> OnInput
  (Nothing, OnPane) | not (paned model) -> OnInput
  (Nothing, chosen) -> chosen

bodyHeight :: Model -> Int -> Int
bodyHeight model dialogRows = max 1 (max 4 (snd model.size) - 3 - dialogRows)

overPane :: Model -> Int -> (Int, Int) -> Bool
overPane model dialogRows =
  Pane.covers
    (max 10 (fst model.size))
    (bodyHeight model dialogRows)
    (Pane.split model.size model.pane)

reflow :: Model -> Model
reflow model =
  model
    { transcript = Layout.resize model.layoutMap model.transcript (transcriptWidth model)
    }

workingIn :: Text -> Text
workingIn directory = "Working directory: " <> directory

activity :: Model -> Maybe Text
activity model = case model.phase of
  Idle -> Nothing
  Working {activity = current} -> Just current

dialog :: Model -> Maybe Dialog
dialog model = (.dialog) <$> pendingOf model

pendingOf :: Model -> Maybe Pending
pendingOf model = case model.phase of
  Working {pending} -> pending
  Idle -> Nothing

busy :: Model -> Bool
busy = isJust . activity

closeReply :: Reply -> Reply
closeReply = \case
  Streaming -> Interrupted
  Silent -> Silent
  Interrupted -> Interrupted

entries :: Model -> [Transcript.Entry]
entries model = Layout.entries model.transcript

authOf :: Model -> Provider -> Auth
authOf model provider = fromMaybe Unknown (lookup provider model.auth)

setAuth :: Model -> Provider -> Auth -> Model
setAuth model provider state =
  model
    { auth =
        [(known, updated known current) | (known, current) <- model.auth]
    }
  where
    updated known current
      | known == provider = state
      | otherwise = current

push :: Model -> Transcript.Entry -> Model
push model entry =
  model {transcript = Layout.push model.transcript entry, reply = closeReply model.reply}

pushAll :: Model -> [Transcript.Entry] -> Model
pushAll = foldl push

notice :: Model -> Text -> Model
notice model text = push model (Transcript.Notice text)

failure :: Model -> Error -> Model
failure model reason = push model (Transcript.Failure (Render.failure reason))

busyNotice :: Text
busyNotice = "Busy: wait for the current operation or press Ctrl-C to cancel it."

begin :: Model -> Text -> [Action] -> (Model, [Action])
begin model label actions =
  (model {phase = Working {activity = label, pending = Nothing}, scroll = 0}, actions)

options :: Model -> Prompt.Options
options model = Conversation.options model.conversation

withOptions :: Model -> Prompt.Options -> Model
withOptions model chosen =
  model {conversation = Conversation.withOptions model.conversation chosen}

halted :: Model -> Model
halted model = inspected model Inspection.halted

inspected :: Model -> (Inspection -> Inspection) -> Model
inspected model change = model {inspection = change model.inspection}

composed :: Model -> (Composer -> Composer) -> Model
composed model change = model {composer = change model.composer}

reportError :: Model -> Error -> Model
reportError model = \case
  Error.Cancelled -> notice model "Cancelled."
  reason -> failure model reason
