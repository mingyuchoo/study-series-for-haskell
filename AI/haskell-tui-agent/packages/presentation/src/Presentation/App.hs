module Presentation.App
  ( Auth (..)
  , Dialog (..)
  , Pending (..)
  , DialogView (..)
  , Focus (..)
  , Prefix (..)
  , ToolsPane (..)
  , ToolRecord (..)
  , Phase (..)
  , Reply (..)
  , Model (..)
  , Message (..)
  , Action (..)
  , minSplitWidth
  , start
  , update
  , authOf
  , activity
  , dialog
  , dialogView
  , busy
  , entries
  , toolsPaneVisible
  , toolsPaneWidth
  , transcriptPaneWidth
  , toolsLines
  , runningToolCount
  , selectedLine
  ) where

import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy (CodexPolicy)
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.Completion (Completion)
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt qualified as Prompt
import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Char (isControl)
import Data.Foldable (find)
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Input.Events (Key (..), Modifier (MAlt, MCtrl, MMeta, MShift))
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model qualified as Identity
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.AppInfo qualified as AppInfo
import Presentation.Approval qualified as Approval
import Presentation.Command (Command)
import Presentation.Command qualified as Command
import Presentation.Editor (Editor)
import Presentation.Editor qualified as Editor
import Presentation.Layout (Layout)
import Presentation.Layout qualified as Layout
import Presentation.Render qualified as Render
import Presentation.Syntax qualified as Syntax
import Presentation.ToolNames (ToolNames)
import Presentation.ToolNames qualified as ToolNames
import Presentation.Transcript qualified as Transcript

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

data Focus
  = Input
  | Transcript
  | Tools
  deriving stock (Eq, Show)

data Prefix
  = NoPrefix
  | CtrlX
  deriving stock (Eq, Show)

data ToolsPane
  = ToolsAutoHidden
  | ToolsShown
  | ToolsHidden
  deriving stock (Eq, Show)

data ToolRecord = ToolRecord
  { id :: Text
  , turn :: Int
  , provider :: Provider
  , name :: Text
  , status :: ToolActivity.Status
  }
  deriving stock (Eq, Show)

data Phase
  = Idle
  | Working {activity :: Text, pending :: Maybe Pending}
  deriving stock (Eq, Show)

data Reply = Silent | Streaming | Interrupted
  deriving stock (Eq, Show)

data Model = Model
  { provider :: Provider
  , conversation :: Conversation
  , auth :: [(Provider, Auth)]
  , transcript :: Layout
  , layoutMap :: Layout.Map
  , reply :: Reply
  , names :: ToolNames
  , tools :: [ToolRecord]
  , toolsPane :: ToolsPane
  , toolsScroll :: Int
  , turns :: Int
  , editor :: Editor
  , killRing :: Text
  , focus :: Focus
  , prefix :: Prefix
  , history :: [Text]
  , recall :: Maybe Int
  , phase :: Phase
  , asks :: Int
  , scroll :: Int
  , transcriptCursor :: Int
  , clipboardStatus :: Maybe Text
  , size :: (Int, Int)
  }

data Message
  = Key Key [Modifier]
  | Pasted Text
  | Wheel Int
  | Clicked Int Int
  | HistoryLoaded Provider [Text]
  | HistoryFailed Error
  | ClipboardFailed Text
  | Resized Int Int
  | AgentEvent Event
  | Asked Interaction.Request
  | Armed Int
  | StatusChecked Provider (Either Error AuthStatus)
  | SignInFinished Provider (Either Error AuthStatus)
  | SignOutFinished Provider (Either Error ())
  | ModelsListed Provider (Either Error [Identity.Model])
  | TurnFinished (Either Error (Conversation, Completion))
  | Finished
  deriving stock (Eq, Show)

data Action
  = CheckStatus [Provider]
  | LoadHistory Provider
  | SignIn Provider Bool
  | SignOut Provider
  | ListModels Provider
  | SendTurn Conversation Text
  | Respond Interaction.Response
  | Arm Int
  | CopyClipboard Text
  | Cancel
  | Quit
  deriving stock (Eq, Show)

greeting :: Text
greeting = AppInfo.name <> " " <> AppInfo.version <> " · type /help for commands"

minSplitWidth :: Int
minSplitWidth = 64

toolsPaneVisibleFor :: ToolsPane -> (Int, Int) -> Bool
toolsPaneVisibleFor pane (columns, _) = pane == ToolsShown && max 10 columns >= minSplitWidth

toolsPaneVisible :: Model -> Bool
toolsPaneVisible model = toolsPaneVisibleFor model.toolsPane model.size

toolsPaneWidthFor :: ToolsPane -> (Int, Int) -> Int
toolsPaneWidthFor pane size@(columns, _)
  | toolsPaneVisibleFor pane size =
      let width = max 10 columns
       in max 24 (min 36 ((width * 3) `div` 10))
  | otherwise = 0

toolsPaneWidth :: Model -> Int
toolsPaneWidth model = toolsPaneWidthFor model.toolsPane model.size

transcriptPaneWidthFor :: ToolsPane -> (Int, Int) -> Int
transcriptPaneWidthFor pane size@(columns, _) = max 10 columns - toolsPaneWidthFor pane size

transcriptPaneWidth :: Model -> Int
transcriptPaneWidth model = transcriptPaneWidthFor model.toolsPane model.size

layoutWidthFor :: ToolsPane -> (Int, Int) -> Int
layoutWidthFor pane size = max 9 (transcriptPaneWidthFor pane size - 1)

dialogWidth :: (Int, Int) -> Int
dialogWidth (columns, _) = max 10 columns

runningToolCount :: Model -> Int
runningToolCount model =
  length
    [ item
    | item <- model.tools
    , item.status == ToolActivity.Running || item.status == ToolActivity.Pending
    ]

start :: Provider -> Layout.Map -> (Int, Int) -> (Model, [Action])
start provider layoutMap size =
  ( Model
      { provider
      , conversation = Conversation.start Nothing provider Prompt.defaultOptions
      , auth = map (,Unknown) Provider.all
      , transcript =
          Layout.push
            (Layout.empty (layoutWidthFor ToolsAutoHidden size))
            (Transcript.Notice greeting)
      , layoutMap
      , reply = Silent
      , names = ToolNames.empty
      , tools = []
      , toolsPane = ToolsAutoHidden
      , toolsScroll = 0
      , turns = 0
      , editor = Editor.empty
      , killRing = Text.empty
      , focus = Input
      , prefix = NoPrefix
      , history = []
      , recall = Nothing
      , phase = Working {activity = "Checking sign-in status", pending = Nothing}
      , asks = 0
      , scroll = 0
      , transcriptCursor = 0
      , clipboardStatus = Nothing
      , size
      }
  , [CheckStatus Provider.all, LoadHistory provider]
  )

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

dialogCapacity :: Model -> Int
dialogCapacity model = max 1 (snd model.size - 6)

dialogBody :: Model -> Dialog -> [Text]
dialogBody model current = concatMap (Transcript.wrapPlain (dialogWidth model.size)) described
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
  Permission _
    | not pending.armed -> "Read the request; keys are accepted in a moment"
    | hidden > 0 -> more <> " to read all of it before allowing. [n] deny"
    | otherwise -> "Allow this request once? [y] allow  [n] deny (Enter/Esc: deny)"
  Questions {}
    | hidden > 0 -> more <> ". Type an answer and press Enter (Esc/C-g: cancel)"
    | otherwise -> "Type an answer and press Enter (Esc/C-g: cancel)"
  where
    more = Text.pack (show hidden) <> " more line(s) below: C-v/PgDn"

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

withTranscript :: Model -> Layout -> Model
withTranscript model next =
  model
    { transcript = next
    , scroll = adjustedScroll
    , transcriptCursor = adjustedCursor
    }
  where
    delta = Layout.total next - Layout.total model.transcript
    limit = max 0 (Layout.total next - transcriptHeight model)
    maxCursor = max 0 (Layout.total next - 1)
    adjustedScroll
      | model.scroll > 0 = max 0 (min limit (model.scroll + delta))
      | otherwise = 0
    adjustedCursor
      | model.scroll > 0 || model.focus == Transcript =
          max 0 (min maxCursor (model.transcriptCursor + delta))
      | otherwise = 0

push :: Model -> Transcript.Entry -> Model
push model entry =
  (withTranscript model (Layout.push model.transcript entry))
    { reply = closeReply model.reply
    }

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

providerOnly :: Model -> Provider -> Text -> (Model, [Action]) -> (Model, [Action])
providerOnly model provider setting applied
  | model.provider == provider = applied
  | otherwise =
      ( push model $
          Transcript.Failure (setting <> " is only supported by " <> Provider.displayName provider)
      , []
      )

setPermissionMode :: Model -> ClaudePermissionMode -> (Model, [Action])
setPermissionMode model mode =
  providerOnly
    model
    Provider.Claude
    "/permission"
    ( notice
        (withOptions model (options model) {Prompt.claudePermissionMode = mode})
        ("Permission mode: " <> ClaudePermissionMode.toText mode)
    , []
    )

setCodexPolicy :: Model -> CodexPolicy -> Text -> (Model, [Action])
setCodexPolicy model policy description =
  providerOnly
    model
    Provider.Codex
    "/approval and /sandbox"
    (notice (withOptions model (options model) {Prompt.codexPolicy = policy}) description, [])

setFormat :: Model -> ReplyFormat -> (Model, [Action])
setFormat model format
  | format == (options model).replyFormat =
      (notice model ("Already replying in " <> ReplyFormat.toText format), [])
  | otherwise =
      ( notice
          (withOptions fresh (options model) {Prompt.replyFormat = format})
          ("Reply format: " <> ReplyFormat.toText format <> "; started a new session.")
      , []
      )
  where
    fresh = model {conversation = Conversation.reset model.conversation}

toggleRaw :: Model -> (Model, [Action])
toggleRaw model =
  ( notice (scroll model {transcript = switched} 0) ("Reply view: " <> label)
  , []
  )
  where
    next = case Layout.mode model.transcript of
      Syntax.Rendered -> Syntax.Raw
      Syntax.Raw -> Syntax.Rendered
    switched = Layout.setMode model.layoutMap model.transcript next
    label = case next of
      Syntax.Rendered -> "rendered"
      Syntax.Raw -> "raw"

applyToolsPane :: Model -> ToolsPane -> Model
applyToolsPane model nextPane =
  clampToolsScroll
    ( scroll
        model
          { toolsPane = nextPane
          , focus = adjustedFocus
          , prefix = NoPrefix
          , transcript = resizedTranscript
          }
        0
    )
  where
    visible = toolsPaneVisibleFor nextPane model.size
    adjustedFocus
      | not visible && model.focus == Tools = Input
      | otherwise = model.focus
    targetWidth = layoutWidthFor nextPane model.size
    resizedTranscript = Layout.resize model.layoutMap model.transcript targetWidth

toggleToolsPane :: Model -> Model
toggleToolsPane model = applyToolsPane model nextPane
  where
    nextPane = case model.toolsPane of
      ToolsShown -> ToolsHidden
      ToolsAutoHidden -> ToolsShown
      ToolsHidden -> ToolsShown

closeToolsPane :: Model -> Model
closeToolsPane model = applyToolsPane model ToolsHidden

toggleToolsCommand :: Model -> (Model, [Action])
toggleToolsCommand model = (notice updated label, [])
  where
    updated = toggleToolsPane model
    label = case updated.toolsPane of
      ToolsShown
        | toolsPaneVisible updated -> "Tool activity pane: shown"
        | otherwise -> "Tool activity pane: enabled (widen terminal to view)"
      _ -> "Tool activity pane: hidden"

switchProvider :: Model -> Provider -> (Model, [Action])
switchProvider model provider
  | provider == model.provider =
      (notice model ("Already using " <> Provider.displayName provider), [])
  | otherwise =
      ( notice
          model
            { provider
            , conversation =
                Conversation.start Nothing provider (options model) {Prompt.model = Nothing}
            , names = ToolNames.empty
            }
          ("Switched to " <> Provider.displayName provider <> "; started a new session.")
      , [LoadHistory provider]
      )

runsOperation :: Command -> Bool
runsOperation = \case
  Command.ShowHelp -> False
  Command.ToggleRaw -> False
  Command.ToggleTools -> False
  Command.Quit -> False
  Command.Skip -> False
  Command.Invalid _ -> False
  _ -> True

execute :: Model -> Command -> (Model, [Action])
execute model command
  | busy model && runsOperation command = (notice model busyNotice, [])
  | otherwise = case command of
      Command.Skip -> (model, [])
      Command.Quit -> (model, [Quit])
      Command.ShowHelp -> (pushAll model (map Transcript.Notice Command.help), [])
      Command.Invalid message -> (push model (Transcript.Failure message), [])
      Command.Send text ->
        begin
          (push model (Transcript.User text)) {reply = Silent, turns = model.turns + 1}
          ("Waiting for " <> name)
          [SendTurn model.conversation text]
      Command.Login {deviceCode} ->
        begin model ("Signing in to " <> name) [SignIn model.provider deviceCode]
      Command.Logout -> begin model ("Signing out of " <> name) [SignOut model.provider]
      Command.Status -> begin model "Checking sign-in status" [CheckStatus [model.provider]]
      Command.Models -> begin model "Listing models" [ListModels model.provider]
      Command.SwitchProvider provider -> switchProvider model provider
      Command.NewSession ->
        ( notice
            model {conversation = Conversation.reset model.conversation}
            "Started a new session."
        , []
        )
      Command.Resume session ->
        ( notice
            model {conversation = Conversation.start (Just session) model.provider (options model)}
            ("Continuing session " <> session)
        , []
        )
      Command.SetModel chosen ->
        ( notice
            model {conversation = Conversation.withModel model.conversation chosen}
            (Render.modelChoice chosen)
        , []
        )
      Command.SetFormat format -> setFormat model format
      Command.ToggleRaw -> toggleRaw model
      Command.ToggleTools -> toggleToolsCommand model
      Command.SetPermissionMode mode -> setPermissionMode model mode
      Command.SetApproval approval ->
        setCodexPolicy
          model
          (options model).codexPolicy {CodexPolicy.approval = approval}
          ("Approval policy: " <> CodexPolicy.approvalToText approval)
      Command.SetSandbox sandbox ->
        setCodexPolicy
          model
          (options model).codexPolicy {CodexPolicy.sandbox = sandbox}
          ("Sandbox: " <> CodexPolicy.sandboxToText sandbox)
  where
    name = Provider.displayName model.provider

remember :: [Text] -> Text -> [Text]
remember history text = case history of
  latest : _ | latest == text -> history
  _ -> text : history

submit :: Model -> (Model, [Action])
submit model =
  execute
    model
      { editor = Editor.empty
      , recall = Nothing
      , scroll = 0
      , history
      }
    (Command.parse text)
  where
    text = Editor.contents model.editor
    history
      | Text.null (Text.strip text) = model.history
      | otherwise = remember model.history text

recall :: Model -> Int -> Model
recall model step = case target of
  Just index
    | Just text <- lookup index (zip [0 ..] model.history) ->
        model {recall = Just index, editor = Editor.ofText text}
  _ -> model {recall = Nothing, editor = Editor.empty}
  where
    target = case model.recall of
      Nothing
        | step > 0 -> Just 0
        | otherwise -> Nothing
      Just index
        | index + step < 0 -> Nothing
        | otherwise -> Just (min (index + step) (length model.history - 1))

transcriptHeight :: Model -> Int
transcriptHeight model = max 1 (snd model.size - 3)

toolsBodyHeight :: Model -> Int
toolsBodyHeight model = max 1 (transcriptHeight model - 1)

toolsContentWidth :: Model -> Int
toolsContentWidth model = max 1 (toolsPaneWidth model - 2)

toolsLines :: Int -> [ToolRecord] -> [(Maybe ToolActivity.Status, Text)]
toolsLines width records
  | null records = [(Nothing, "No tool activity yet.")]
  | otherwise = go Nothing (reverse records)
  where
    go _ [] = []
    go previousTurn (item : rest) =
      header <> entryRows <> go (Just item.turn) rest
      where
        header
          | previousTurn == Just item.turn = []
          | otherwise =
              [(Nothing, "") | isJust previousTurn]
                <> [
                     ( Nothing
                     , "Turn "
                         <> Text.pack (show (max 1 item.turn))
                         <> " · "
                         <> Provider.displayName item.provider
                     )
                   ]
        icon = case item.status of
          ToolActivity.Pending -> "◌ "
          ToolActivity.Running -> "◉ "
          ToolActivity.Completed -> "✓ "
          ToolActivity.Failed -> "✗ "
        suffix = case item.status of
          ToolActivity.Pending -> " (pending)"
          ToolActivity.Running -> " (running)"
          ToolActivity.Completed -> ""
          ToolActivity.Failed -> " (failed)"
        wrapped = Transcript.wrapPlain (max 1 (width - 2)) (item.name <> suffix)
        entryRows = case wrapped of
          [] -> [(Just item.status, icon <> item.name)]
          first : more ->
            (Just item.status, icon <> first)
              : [(Just item.status, "  " <> line) | line <- more]

toolsTotal :: Model -> Int
toolsTotal model = length (toolsLines (toolsContentWidth model) model.tools)

toolsScrollLimit :: Model -> Int
toolsScrollLimit model = max 0 (toolsTotal model - toolsBodyHeight model)

clampToolsScroll :: Model -> Model
clampToolsScroll model =
  model {toolsScroll = max 0 (min (toolsScrollLimit model) model.toolsScroll)}

scrollTools :: Model -> Int -> Model
scrollTools model step =
  model {toolsScroll = max 0 (min (toolsScrollLimit model) (model.toolsScroll + step))}

scrollToolsToTop :: Model -> Model
scrollToolsToTop model = model {toolsScroll = toolsScrollLimit model}

scrollToolsToBottom :: Model -> Model
scrollToolsToBottom model = model {toolsScroll = 0}

scrollLimit :: Model -> Int
scrollLimit model = max 0 (Layout.total model.transcript - transcriptHeight model)

scroll :: Model -> Int -> Model
scroll model step =
  model
    { scroll = nextScroll
    , transcriptCursor = max nextScroll (min topVisible shiftedCursor)
    }
  where
    nextScroll = max 0 (min (scrollLimit model) (model.scroll + step))
    maxCursor = max 0 (Layout.total model.transcript - 1)
    topVisible = min maxCursor (nextScroll + transcriptHeight model - 1)
    shiftedCursor = max 0 (min maxCursor (model.transcriptCursor + step))

scrollToTop :: Model -> Model
scrollToTop model =
  model
    { scroll = scrollLimit model
    , transcriptCursor = max 0 (Layout.total model.transcript - 1)
    }

scrollToBottom :: Model -> Model
scrollToBottom model = model {scroll = 0, transcriptCursor = 0}

moveTranscriptCursor :: Model -> Int -> Model
moveTranscriptCursor model step =
  model
    { transcriptCursor = nextCursor
    , scroll = nextScroll
    }
  where
    height = transcriptHeight model
    maxCursor = max 0 (Layout.total model.transcript - 1)
    nextCursor = max 0 (min maxCursor (model.transcriptCursor + step))
    nextScroll
      | nextCursor >= model.scroll + height =
          min (scrollLimit model) (nextCursor - height + 1)
      | nextCursor < model.scroll = nextCursor
      | otherwise = model.scroll

selectedLine :: Model -> Maybe Transcript.Line
selectedLine model = case Layout.window model.transcript 1 model.transcriptCursor of
  [line] -> Just line
  _ -> Nothing

cycleFocus :: Model -> Model
cycleFocus model = case model.focus of
  Input ->
    model
      { focus = Transcript
      , prefix = NoPrefix
      , transcriptCursor = clampedCursor
      }
  Transcript
    | toolsPaneVisible model -> model {focus = Tools, prefix = NoPrefix}
    | otherwise -> model {focus = Input, prefix = NoPrefix}
  Tools -> model {focus = Input, prefix = NoPrefix}
  where
    maxCursor = max 0 (Layout.total model.transcript - 1)
    topVisible = min maxCursor (model.scroll + transcriptHeight model - 1)
    clampedCursor = max model.scroll (min topVisible model.transcriptCursor)

closeDialog :: Model -> Model
closeDialog model = case model.phase of
  Working {activity = current, pending = Just waiting} ->
    model {phase = Working {activity = current, pending = Nothing}, editor = waiting.draft}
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
  respond model response (verb <> " " <> Approval.subject request)
  where
    verb = case response of
      Interaction.Allow -> "Allowed"
      _ -> "Declined"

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
      ( withDialog model {editor = Editor.empty} Questions {remaining = rest, answers = collected}
      , []
      )
    where
      collected = (question.id, Approval.choice question (Editor.contents model.editor)) : answers

isCtrl :: [Modifier] -> Bool
isCtrl = elem MCtrl

isMeta :: [Modifier] -> Bool
isMeta modifiers = MMeta `elem` modifiers || MAlt `elem` modifiers

isShift :: [Modifier] -> Bool
isShift = elem MShift

change :: Model -> (Editor -> Editor) -> Model
change model apply = model {editor = apply model.editor, recall = Nothing}

killWith :: Model -> (Editor -> (Text, Editor)) -> Model
killWith model cut =
  let (killed, edited) = cut model.editor
      ring
        | Text.null killed = model.killRing
        | otherwise = killed
   in model {editor = edited, killRing = ring, recall = Nothing}

insert :: Char -> Editor -> Editor
insert character current = Editor.insert current character

edit :: Model -> Key -> [Modifier] -> Model
edit model pressed modifiers = case pressed of
  KBS | isMeta modifiers -> killWith model Editor.cutWord
  KBS -> change model Editor.backspace
  KDel -> change model Editor.delete
  KLeft | isMeta modifiers -> change model Editor.wordLeft
  KLeft -> change model Editor.left
  KRight | isMeta modifiers -> change model Editor.wordRight
  KRight -> change model Editor.right
  KHome -> change model Editor.home
  KEnd -> change model Editor.end
  KChar 'a' | isCtrl modifiers -> change model Editor.home
  KChar 'e' | isCtrl modifiers -> change model Editor.end
  KChar 'b' | isCtrl modifiers -> change model Editor.left
  KChar 'f' | isCtrl modifiers -> change model Editor.right
  KChar 'b' | isMeta modifiers -> change model Editor.wordLeft
  KChar 'f' | isMeta modifiers -> change model Editor.wordRight
  KChar 'h' | isCtrl modifiers -> change model Editor.backspace
  KChar 'd' | isCtrl modifiers -> change model Editor.delete
  KChar 'd' | isMeta modifiers -> killWith model Editor.cutWordForward
  KChar 'u' | isCtrl modifiers -> killWith model Editor.cutToStart
  KChar 'k' | isCtrl modifiers -> killWith model Editor.cutToEnd
  KChar 'w' | isCtrl modifiers -> killWith model Editor.cutWord
  KChar 'y' | isCtrl modifiers -> change model (`Editor.insertText` model.killRing)
  KChar 't' | isCtrl modifiers -> change model Editor.transpose
  KChar character | null modifiers -> change model (insert character)
  _ -> model

pasteCharacter :: Char -> Maybe Char
pasteCharacter character
  | character `elem` ['\n', '\r', '\t'] = Just ' '
  | isControl character = Nothing
  | otherwise = Just character

pasted :: Model -> Text -> Model
pasted model text = case dialog model of
  Just (Permission _) -> model
  _ ->
    change
      model {focus = Input, prefix = NoPrefix}
      (\current -> Text.foldl' Editor.insert current cleaned)
  where
    cleaned = Text.pack (mapMaybe pasteCharacter (Text.unpack text))

interrupt :: Model -> (Model, [Action])
interrupt model = case dialog model of
  Just current -> cancelDialog model current
  Nothing
    | busy model -> (notice model "Cancelling…", [Cancel])
    | not (Editor.isEmpty model.editor) ->
        (model {editor = Editor.empty, recall = Nothing, prefix = NoPrefix}, [])
    | otherwise -> (model, [Quit])

keyboardQuit :: Model -> (Model, [Action])
keyboardQuit model = case dialog model of
  Just current -> cancelDialog model current
  Nothing
    | model.focus /= Input -> (model {focus = Input, prefix = NoPrefix}, [])
    | not (Editor.isEmpty model.editor) ->
        (model {editor = Editor.empty, recall = Nothing, prefix = NoPrefix}, [])
    | otherwise -> (model {prefix = NoPrefix}, [])

page :: Model -> Int
page model = max 1 (transcriptHeight model `div` 2)

toolsPage :: Model -> Int
toolsPage model = max 1 (toolsBodyHeight model `div` 2)

scrollDialog :: Model -> Pending -> Int -> Model
scrollDialog model pending pages = scrollDialogLines model pending (pages * dialogCapacity model)

scrollDialogLines :: Model -> Pending -> Int -> Model
scrollDialogLines model pending rows =
  withPending model pending {offset = max 0 (min (dialogExcess model pending) moved)}
  where
    moved = dialogOffset model pending + rows

wheel :: Model -> Int -> Model
wheel model rows = case find (dialogOverflows model) (pendingOf model) of
  Just pending -> scrollDialogLines model pending (negate rows)
  Nothing
    | model.focus == Tools -> scrollTools model rows
    | otherwise -> scroll model rows

clicked :: Model -> Int -> Int -> (Model, [Action])
clicked model column row
  | isJust (dialog model) = (model, [])
  | row >= 1 && row <= transcriptHeight model
  , toolsPaneVisible model
  , column >= transcriptPaneWidth model =
      (model {focus = Tools, prefix = NoPrefix, clipboardStatus = Nothing}, [])
  | row >= 1 && row <= transcriptHeight model = clickTranscript model column row
  | row >= snd model.size - 1 =
      (model {focus = Input, prefix = NoPrefix, clipboardStatus = Nothing}, [])
  | otherwise = (model, [])

clickTranscript :: Model -> Int -> Int -> (Model, [Action])
clickTranscript model column row = case clickedLine of
  Nothing -> (model {focus = Transcript, prefix = NoPrefix, clipboardStatus = Nothing}, [])
  Just (cursorOffset, line) -> case Transcript.urlAtColumn column line of
    Just target ->
      ( model
          { focus = Transcript
          , prefix = NoPrefix
          , transcriptCursor = cursorOffset
          , clipboardStatus = Just ("Copied URL: " <> target)
          }
      , [CopyClipboard target]
      )
    Nothing ->
      ( model
          { focus = Transcript
          , prefix = NoPrefix
          , transcriptCursor = cursorOffset
          , clipboardStatus = Nothing
          }
      , []
      )
  where
    height = transcriptHeight model
    visible = Layout.window model.transcript height model.scroll
    padTop = max 0 (height - length visible)
    index = (row - 1) - padTop
    clickedLine = case drop index visible of
      line : _ | index >= 0 -> Just (model.scroll + (length visible - 1 - index), line)
      _ -> Nothing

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

ctrlXKey :: Model -> Key -> [Modifier] -> (Model, [Action])
ctrlXKey model pressed modifiers = case pressed of
  KChar 'o' | null modifiers || isCtrl modifiers -> (cycleFocus model, [])
  KChar 't' | null modifiers || isCtrl modifiers -> (toggleToolsPane model, [])
  KChar '1' | null modifiers -> (closeToolsPane model, [])
  KChar 'c' | isCtrl modifiers -> (cleared, [Quit])
  KChar 'g' | isCtrl modifiers -> (cleared, [])
  KEsc -> (cleared, [])
  _ -> (cleared, [])
  where
    cleared = model {prefix = NoPrefix}

scrollActivePage :: Model -> Int -> Model
scrollActivePage model direction
  | model.focus == Tools = scrollTools model (direction * toolsPage model)
  | otherwise = scroll model (direction * page model)

scrollActiveLine :: Model -> Int -> Model
scrollActiveLine model step
  | model.focus == Tools = scrollTools model step
  | model.focus == Transcript = moveTranscriptCursor model step
  | otherwise = scroll model step

scrollActiveTop :: Model -> Model
scrollActiveTop model
  | model.focus == Tools = scrollToolsToTop model
  | otherwise = scrollToTop model

scrollActiveBottom :: Model -> Model
scrollActiveBottom model
  | model.focus == Tools = scrollToolsToBottom model
  | otherwise = scrollToBottom model

copySelected :: Model -> (Model, [Action])
copySelected model = case selectedLine model of
  Nothing -> (model, [])
  Just line -> case Transcript.lineFirstUrl line of
    Just target ->
      (model {clipboardStatus = Just ("Copied URL: " <> target)}, [CopyClipboard target])
    Nothing ->
      (model {clipboardStatus = Just "Copied line"}, [CopyClipboard (Transcript.lineText line)])

enterTranscriptLine :: Model -> (Model, [Action])
enterTranscriptLine model = case selectedLine model >>= Transcript.lineFirstUrl of
  Just target ->
    (model {clipboardStatus = Just ("Copied URL: " <> target)}, [CopyClipboard target])
  Nothing -> (model {focus = Input, clipboardStatus = Nothing}, [])

paneReadKey :: Model -> Key -> [Modifier] -> (Model, [Action])
paneReadKey model pressed modifiers = case pressed of
  KUp -> (scrollActiveLine model 1, [])
  KDown -> (scrollActiveLine model (-1), [])
  KChar 'p' | null modifiers || isCtrl modifiers -> (scrollActiveLine model 1, [])
  KChar 'n' | null modifiers || isCtrl modifiers -> (scrollActiveLine model (-1), [])
  KChar ' ' | null modifiers -> (scrollActivePage model (-1), [])
  KChar 'b' | null modifiers -> (scrollActivePage model 1, [])
  KChar 'w' | isMeta modifiers && model.focus == Transcript -> copySelected model
  KBS -> (scrollActivePage model 1, [])
  KDel -> (scrollActivePage model 1, [])
  KHome -> (scrollActiveTop model, [])
  KEnd -> (scrollActiveBottom model, [])
  KChar '<' | null modifiers -> (scrollActiveTop model, [])
  KChar '>' | null modifiers -> (scrollActiveBottom model, [])
  KEsc -> (model {focus = Input}, [])
  KEnter
    | model.focus == Transcript -> enterTranscriptLine model
    | otherwise -> (model {focus = Input}, [])
  KChar 'q' | null modifiers -> (model {focus = Input}, [])
  _ -> (model, [])

key :: Model -> Key -> [Modifier] -> (Model, [Action])
key model pressed modifiers
  | model.prefix == CtrlX = ctrlXKey model pressed modifiers
  | otherwise = case (pressed, dialog model) of
      (KChar 'c', _) | isCtrl modifiers -> interrupt model
      (KChar 'g', _) | isCtrl modifiers -> keyboardQuit model
      (KChar 'x', Nothing) | isCtrl modifiers -> (model {prefix = CtrlX}, [])
      (KChar 'd', Nothing)
        | model.focus == Input
        , isCtrl modifiers
        , Editor.isEmpty model.editor
        , not (busy model) ->
            (model, [Quit])
      (KPageUp, _) | Just pending <- overflowing -> (scrollDialog model pending (-1), [])
      (KPageDown, _) | Just pending <- overflowing -> (scrollDialog model pending 1, [])
      (KChar 'v', _)
        | isMeta modifiers
        , Just pending <- overflowing ->
            (scrollDialog model pending (-1), [])
      (KChar 'v', _)
        | isCtrl modifiers
        , Just pending <- overflowing ->
            (scrollDialog model pending 1, [])
      (KUp, Just (Permission _))
        | Just pending <- overflowing ->
            (scrollDialogLines model pending (-1), [])
      (KDown, Just (Permission _))
        | Just pending <- overflowing ->
            (scrollDialogLines model pending 1, [])
      (KChar 'p', Just (Permission _))
        | isCtrl modifiers
        , Just pending <- overflowing ->
            (scrollDialogLines model pending (-1), [])
      (KChar 'n', Just (Permission _))
        | isCtrl modifiers
        , Just pending <- overflowing ->
            (scrollDialogLines model pending 1, [])
      (KPageUp, Nothing) -> (scrollActivePage model 1, [])
      (KPageDown, Nothing) -> (scrollActivePage model (-1), [])
      (KChar 'v', Nothing) | isMeta modifiers -> (scrollActivePage model 1, [])
      (KChar 'v', Nothing) | isCtrl modifiers -> (scrollActivePage model (-1), [])
      (KChar '<', Nothing) | isMeta modifiers -> (scrollActiveTop model, [])
      (KChar '>', Nothing) | isMeta modifiers -> (scrollActiveBottom model, [])
      (KUp, Nothing) | isShift modifiers -> (scrollActiveLine model 1, [])
      (KDown, Nothing) | isShift modifiers -> (scrollActiveLine model (-1), [])
      (KChar '\t', Nothing) | null modifiers -> (cycleFocus model, [])
      (_, Just (Permission request)) -> permissionKey model request pressed modifiers
      (KEsc, Just current@Questions {}) -> cancelDialog model current
      (KEnter, Just Questions {remaining, answers}) -> answerQuestion model remaining answers
      (_, Nothing) | model.focus /= Input -> paneReadKey model pressed modifiers
      (KEnter, Nothing) -> submit model
      (KUp, Nothing) -> (recall model 1, [])
      (KDown, Nothing) -> (recall model (-1), [])
      (KChar 'p', Nothing) | isCtrl modifiers || isMeta modifiers -> (recall model 1, [])
      (KChar 'n', Nothing) | isCtrl modifiers || isMeta modifiers -> (recall model (-1), [])
      _ -> (edit model pressed modifiers, [])
  where
    overflowing = find (dialogOverflows model) (pendingOf model)

appendText :: Model -> Text -> Model
appendText model delta = case extended of
  Just nextTranscript -> withTranscript model nextTranscript
  Nothing ->
    ( withTranscript
        model
        ( Layout.push
            model.transcript
            (Transcript.Assistant speaker (options model).replyFormat delta)
        )
    )
      { reply = Streaming
      }
  where
    speaker = case model.reply of
      Silent -> Just model.provider
      _ -> Nothing
    extended
      | model.reply == Streaming = Layout.extendAssistant model.transcript delta
      | otherwise = Nothing

upsertTool :: ToolRecord -> [ToolRecord] -> [ToolRecord]
upsertTool entry = go []
  where
    go seen = \case
      [] -> entry : reverse seen
      current : older
        | current.id == entry.id ->
            reverse seen
              <> (current {name = entry.name, status = entry.status} : older)
        | otherwise -> go (current : seen) older

showTool :: Model -> ToolActivity -> Model
showTool model reported =
  updated {toolsScroll = adjustedScroll}
  where
    (names, resolved) = ToolNames.resolve model.names reported
    record =
      ToolRecord
        { id = resolved.id
        , turn = max 1 model.turns
        , provider = model.provider
        , name = fromMaybe "tool" resolved.name
        , status = resolved.status
        }
    opened = case model.toolsPane of
      ToolsAutoHidden -> applyToolsPane model ToolsShown
      _ -> model
    beforeTotal = toolsTotal opened
    updated =
      opened
        { names
        , tools = upsertTool record opened.tools
        , reply = closeReply opened.reply
        }
    afterTotal = toolsTotal updated
    delta = afterTotal - beforeTotal
    limit = toolsScrollLimit updated
    adjustedScroll
      | opened.toolsScroll > 0 = max 0 (min limit (opened.toolsScroll + delta))
      | otherwise = 0

agentEvent :: Model -> Event -> Model
agentEvent model = \case
  Event.Text "" -> model
  Event.Text delta -> appendText model delta
  Event.Tool reported -> showTool model reported
  Event.Status message -> notice model message
  event@Event.Authorization {} -> maybe model (notice model) (Render.event event)
  Event.Session _ -> model

dialogOf :: Interaction.Request -> Dialog
dialogOf = \case
  Interaction.Questions remaining -> Questions {remaining, answers = []}
  request -> Permission request

asked :: Model -> Interaction.Request -> (Model, [Action])
asked model request =
  ( model
      { editor = Editor.empty
      , focus = Input
      , prefix = NoPrefix
      , asks = serial
      , phase =
          Working
            { activity = fromMaybe "Answering the agent" (activity model)
            , pending =
                Just
                  Pending
                    { dialog = dialogOf request
                    , draft = model.editor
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

reportError :: Model -> Error -> Model
reportError model = \case
  Error.Cancelled -> notice model "Cancelled."
  reason -> failure model reason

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
    | streamed || Text.null completion.text -> settled
    | otherwise ->
        push
          settled
          (Transcript.Assistant (Just model.provider) (options model).replyFormat completion.text)
    where
      streamed = model.reply /= Silent
      settled = model {conversation, reply = closeReply model.reply}
  Left reason -> reportError model {reply = closeReply model.reply} reason

resized :: Model -> (Int, Int) -> Model
resized model size =
  clampToolsScroll
    ( scroll
        model
          { size
          , focus = adjustedFocus
          , transcript =
              Layout.resize model.layoutMap model.transcript (layoutWidthFor model.toolsPane size)
          }
        0
    )
  where
    adjustedFocus
      | not (toolsPaneVisibleFor model.toolsPane size) && model.focus == Tools = Input
      | otherwise = model.focus

update :: Model -> Message -> (Model, [Action])
update model = \case
  Key pressed modifiers -> key model {clipboardStatus = Nothing} pressed modifiers
  Pasted text -> (pasted model {clipboardStatus = Nothing} text, [])
  Wheel rows -> (wheel model {clipboardStatus = Nothing} rows, [])
  Clicked column row -> clicked model column row
  HistoryLoaded provider items
    | provider == model.provider -> (model {history = items, recall = Nothing}, [])
    | otherwise -> (model, [])
  HistoryFailed reason -> (failure model reason, [])
  ClipboardFailed reason -> (notice model ("Clipboard copy failed: " <> reason), [])
  Resized columns rows -> (resized model (columns, rows), [])
  AgentEvent event -> (agentEvent model event, [])
  Asked request -> asked model request
  Armed serial -> (arm model serial, [])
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
  Finished -> (closed {phase = Idle, reply = closeReply closed.reply}, [])
    where
      closed = closeDialog model
