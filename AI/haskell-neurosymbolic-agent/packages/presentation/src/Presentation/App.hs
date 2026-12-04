module Presentation.App
  ( Auth (..)
  , Dialog (..)
  , Pending (..)
  , DialogView (..)
  , Phase (..)
  , Reply (..)
  , Model (..)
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
import Data.List (nub)
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Input.Events (Key (..), Modifier (MCtrl))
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
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as VerificationActivity
import Presentation.AppInfo qualified as AppInfo
import Presentation.Approval qualified as Approval
import Presentation.Command (Checking, Command)
import Presentation.Command qualified as Command
import Presentation.Editor (Editor)
import Presentation.Editor qualified as Editor
import Presentation.Layout (Layout)
import Presentation.Layout qualified as Layout
import Presentation.Render qualified as Render
import Presentation.ToolNames (ToolNames)
import Presentation.ToolNames qualified as ToolNames
import Presentation.Transcript qualified as Transcript
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.Proof qualified as Proof
import Reasoning.PropertyTest qualified as PropertyTest
import Reasoning.Repair (Repair)
import Reasoning.Repair qualified as Repair
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Reasoning.Verification (Outcome)
import Reasoning.Verification qualified as Verification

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

data Reply = Silent | Streaming | Interrupted
  deriving stock (Eq, Show)

data Model = Model
  { provider :: Provider
  , directory :: Text
  , conversation :: Conversation
  , auth :: [(Provider, Auth)]
  , transcript :: Layout
  , layoutMap :: Layout.Map
  , reply :: Reply
  , names :: ToolNames
  , editor :: Editor
  , history :: [Text]
  , recall :: Maybe Int
  , proved :: Maybe (Text, Text)
  , checking :: Checking
  , check :: Maybe ProjectCheck.Command
  , runner :: Maybe PropertyTest.Runner
  , touched :: Bool
  , changed :: [Text]
  , owed :: Bool
  , briefing :: Maybe Text
  , mending :: Maybe Repair.Limit
  , repair :: Repair
  , mend :: Maybe (Int, Int)
  , phase :: Phase
  , asks :: Int
  , scroll :: Int
  , size :: (Int, Int)
  }

data Message
  = Key Key [Modifier]
  | Pasted Text
  | Wheel Int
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
  | Respond Interaction.Response
  | Arm Int
  | Cancel
  | Quit
  deriving stock (Eq, Show)

greeting :: Text
greeting = AppInfo.name <> " " <> AppInfo.version <> " · type /help for commands"

layoutWidth :: (Int, Int) -> Int
layoutWidth (columns, _) = max 10 columns

workingIn :: Text -> Text
workingIn directory = "Working directory: " <> directory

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
      , reply = Silent
      , names = ToolNames.empty
      , editor = Editor.empty
      , history = []
      , recall = Nothing
      , proved = Nothing
      , checking = Command.CheckStated
      , check = Nothing
      , runner = Nothing
      , touched = False
      , changed = []
      , owed = False
      , briefing = Nothing
      , mending = Nothing
      , repair = Repair.idle
      , mend = Nothing
      , phase = Working {activity = "Checking sign-in status", pending = Nothing}
      , asks = 0
      , scroll = 0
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
    "/permission-mode"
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
  Command.ChangeDirectory Nothing -> False
  Command.ShowProof -> False
  Command.SetChecking _ -> False
  Command.SetCheck _ -> False
  Command.SetRepair _ -> False
  Command.ShowRepair -> False
  Command.SetRunner _ -> False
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
      Command.Send text -> send model text
      Command.Prove text -> prove model text
      Command.ShowProof -> (showProof model, [])
      Command.SetChecking enabled -> (setChecking model enabled, [])
      Command.SetCheck chosen -> (setCheck model chosen, [])
      Command.RunCheck -> runCheck model
      Command.SetRepair chosen -> (setRepair model chosen, [])
      Command.ShowRepair -> (notice model (repairSetting model), [])
      Command.SetRunner chosen -> (setRunner model chosen, [])
      Command.Probe text -> probe model text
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
      Command.ChangeDirectory Nothing -> (notice model (workingIn model.directory), [])
      Command.ChangeDirectory (Just path) ->
        begin model "Changing the working directory" [ChangeDirectory path]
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

send :: Model -> Text -> (Model, [Action])
send model text =
  begin
    (informed (push (halted model) (Transcript.User text)))
      { reply = Silent
      , touched = False
      , changed = []
      , briefing = Nothing
      }
    ("Waiting for " <> Provider.displayName model.provider)
    [SendTurn model.conversation text model.briefing model.checking]
  where
    informed shown
      | isJust model.briefing = notice shown "Sent with the result the harness last reported."
      | otherwise = shown

halted :: Model -> Model
halted model = model {repair = Repair.idle, mend = Nothing}

signalled :: Model -> Repair.Signal -> (Model, Repair.Move)
signalled model signal = case model.mending of
  Nothing -> (halted model, Repair.Wait)
  Just limit -> (model {repair = next}, move)
    where
      (next, move) = Repair.step limit model.repair signal

repaired :: Model -> Repair.Signal -> Model
repaired model signal = case signalled model signal of
  (next, Repair.Ask {attempt, limit}) -> next {mend = Just (attempt, limit)}
  (next, Repair.Stop outcome) -> concluded next {mend = Nothing} outcome
  (next, Repair.Wait) -> next {mend = Nothing}

concluded :: Model -> Repair.Outcome -> Model
concluded model outcome = push model (entry label)
  where
    label = Render.repair (Provider.displayName model.provider) outcome
    entry = case outcome of
      Repair.Repaired {} -> Transcript.Verified
      Repair.Exhausted {} -> Transcript.Failure
      Repair.Unchanged {} -> Transcript.Failure

repairSetting :: Model -> Text
repairSetting model = case model.mending of
  Nothing -> "Automatic repair is off; use /repair N to turn it on."
  Just limit ->
    "Automatic repair: when the project check fails, "
      <> Provider.displayName model.provider
      <> " is asked to fix it and the check runs again, at most "
      <> Text.pack (show (Repair.allowed limit))
      <> " time(s). Tool requests are still put to you."
      <> unset
  where
    unset
      | isJust model.check = ""
      | otherwise = " No project check is set yet; use /check COMMAND."

setRepair :: Model -> Maybe Text -> Model
setRepair model = \case
  Nothing -> notice (halted model) {mending = Nothing} "Automatic repair is off."
  Just text -> case Repair.admit text of
    Left reason -> failure model reason
    Right limit -> notice chosen (repairSetting chosen)
      where
        chosen = model {mending = Just limit}

mended :: Model -> ProjectCheck.Command -> Int -> Int -> (Model, [Action])
mended model command attempt limit =
  begin
    (notice model {mend = Nothing} label)
      { reply = Silent
      , touched = False
      , changed = []
      , briefing = Nothing
      }
    ("Waiting for " <> agent <> " to repair (attempt " <> count <> ")")
    [ SendRepair
        model.conversation
        (ProjectCheck.attach (Just report) (Repair.request attempt limit))
        model.checking
    ]
  where
    agent = Provider.displayName model.provider
    count = Text.pack (show attempt) <> "/" <> Text.pack (show limit)
    label = "Repair attempt " <> count <> ": asking " <> agent <> " to fix the failed check."
    report =
      fromMaybe
        ("The project check `" <> ProjectCheck.toText command <> "` failed.")
        model.briefing

setCheck :: Model -> Maybe Text -> Model
setCheck model = \case
  Nothing -> notice (halted model) {check = Nothing, owed = False} "The project check is off."
  Just text -> case ProjectCheck.admit text of
    Left reason -> failure model reason
    Right command ->
      notice
        model {check = Just command}
        ( "Project check: "
            <> ProjectCheck.toText command
            <> " · runs after a turn in which the agent may have changed files, and on /check."
            <> " It runs as you, without a sandbox."
        )

runCheck :: Model -> (Model, [Action])
runCheck model = case model.check of
  Nothing -> (push model (Transcript.Failure "No project check is set; use /check COMMAND."), [])
  Just command -> begin model "Running the project check" [RunCheck command]

setRunner :: Model -> Maybe Text -> Model
setRunner model = \case
  Nothing -> notice model {runner = Nothing} "The property runner is off."
  Just text -> case PropertyTest.admitRunner text of
    Left reason -> failure model reason
    Right chosen ->
      notice
        model {runner = Just chosen}
        ( "Property tests run as: "
            <> PropertyTest.runnerText chosen
            <> " · in the working directory, as you, without a sandbox, after you confirm each one."
        )

probe :: Model -> Text -> (Model, [Action])
probe model text = case (model.runner, Claim.validate text) of
  (Nothing, _) ->
    ( push
        model
        ( Transcript.Failure
            "No property runner is set; use /runner EXT COMMAND, for example /runner py python3."
        )
    , []
    )
  (_, Left reason) -> (failure model reason, [])
  (Just chosen, Right claim) ->
    begin
      (push model (Transcript.User ("/property " <> Claim.toText claim))) {reply = Silent}
      ("Testing with " <> Provider.displayName model.provider)
      [TestProperty model.conversation chosen claim]

prove :: Model -> Text -> (Model, [Action])
prove model text = case Claim.validate text of
  Left reason -> (failure model reason, [])
  Right claim ->
    begin
      (push model (Transcript.User ("/prove " <> Claim.toText claim))) {reply = Silent}
      ("Verifying with " <> Provider.displayName model.provider <> " and Lean")
      [VerifyClaim model.conversation claim]

setChecking :: Model -> Checking -> Model
setChecking model chosen =
  notice model {checking = chosen} $ case chosen of
    Command.CheckAsked ->
      "Lean claims in answers are checked; an answer without any is asked for them."
    Command.CheckStated -> "Lean claims in answers are checked."
    Command.NoChecking -> "Lean claims in answers are no longer checked."

showProof :: Model -> Model
showProof model = case model.proved of
  Nothing -> notice model "Nothing has been verified yet; use /prove CLAIM."
  Just (statement, body) ->
    push model (Transcript.Assistant ReplyFormat.Markdown (Render.proof statement body))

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

scroll :: Model -> Int -> Model
scroll model step = model {scroll = max 0 (min limit (model.scroll + step))}
  where
    limit = max 0 (Layout.total model.transcript - transcriptHeight model)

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
      ( withDialog model {editor = Editor.empty} Questions {remaining = rest, answers = collected}
      , []
      )
    where
      collected = (question.id, Approval.choice question (Editor.contents model.editor)) : answers

isCtrl :: [Modifier] -> Bool
isCtrl = elem MCtrl

change :: Model -> (Editor -> Editor) -> Model
change model apply = model {editor = apply model.editor, recall = Nothing}

insert :: Char -> Editor -> Editor
insert character current = Editor.insert current character

edit :: Model -> Key -> [Modifier] -> Model
edit model pressed modifiers = case pressed of
  KBS -> change model Editor.backspace
  KDel -> change model Editor.delete
  KLeft -> change model Editor.left
  KRight -> change model Editor.right
  KHome -> change model Editor.home
  KEnd -> change model Editor.end
  KChar 'a' | isCtrl modifiers -> change model Editor.home
  KChar 'e' | isCtrl modifiers -> change model Editor.end
  KChar 'u' | isCtrl modifiers -> change model Editor.killToStart
  KChar 'k' | isCtrl modifiers -> change model Editor.killToEnd
  KChar 'w' | isCtrl modifiers -> change model Editor.killWord
  KChar 'd' | isCtrl modifiers -> change model Editor.delete
  KChar '\t' -> change model (insert ' ')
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
  _ -> change model (\current -> Text.foldl' Editor.insert current cleaned)
  where
    cleaned = Text.pack (mapMaybe pasteCharacter (Text.unpack text))

interrupt :: Model -> (Model, [Action])
interrupt model = case dialog model of
  Just current -> cancelDialog model current
  Nothing
    | busy model -> (notice model "Cancelling…", [Cancel])
    | not (Editor.isEmpty model.editor) ->
        (model {editor = Editor.empty, recall = Nothing}, [])
    | otherwise -> (model, [Quit])

page :: Model -> Int
page model = max 1 (transcriptHeight model `div` 2)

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
  Nothing -> scroll model rows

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

key :: Model -> Key -> [Modifier] -> (Model, [Action])
key model pressed modifiers = case (pressed, dialog model) of
  (KChar 'c', _) | isCtrl modifiers -> interrupt model
  (KChar 'd', Nothing)
    | isCtrl modifiers && Editor.isEmpty model.editor && not (busy model) -> (model, [Quit])
  (KPageUp, _) | Just pending <- overflowing -> (scrollDialog model pending (-1), [])
  (KPageDown, _) | Just pending <- overflowing -> (scrollDialog model pending 1, [])
  (KPageUp, _) -> (scroll model (page model), [])
  (KPageDown, _) -> (scroll model (negate (page model)), [])
  (_, Just (Permission request)) -> permissionKey model request pressed modifiers
  (KEsc, Just current@Questions {}) -> cancelDialog model current
  (KEnter, Just Questions {remaining, answers}) -> answerQuestion model remaining answers
  (KEnter, Nothing) -> submit model
  (KUp, Nothing) -> (recall model 1, [])
  (KDown, Nothing) -> (recall model (-1), [])
  _ -> (edit model pressed modifiers, [])
  where
    overflowing = find (dialogOverflows model) (pendingOf model)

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
  Just transcript -> closed {transcript}
  Nothing -> push closed Transcript.Tool {id = resolved.id, line}
  where
    (names, resolved) = ToolNames.resolve model.names reported
    line = Render.tool resolved
    closed =
      model
        { names
        , reply = closeReply model.reply
        , touched = model.touched || altering
        , changed
        }
    finished = reported.status == ToolActivity.Completed
    altering = finished && ToolActivity.alters resolved
    changed
      | finished = nub (model.changed <> ToolActivity.edited resolved)
      | otherwise = model.changed

retried :: VerificationActivity.Stage -> Int -> Bool
retried stage attempt =
  attempt > 1
    && stage `elem` [VerificationActivity.Formalizing, VerificationActivity.Proving]

relabel :: Model -> Text -> Model
relabel model label = case model.phase of
  Working {pending} -> model {phase = Working {activity = label, pending}}
  Idle -> model

verificationEvent :: Model -> VerificationActivity -> Model
verificationEvent model reported = case reported of
  VerificationActivity.Progress {stage, attempt}
    | retried stage attempt ->
        notice (relabel model label) ("Rejected; trying again: " <> label)
    | otherwise -> relabel model label
  VerificationActivity.Verified {} -> push model (Transcript.Verified label)
  VerificationActivity.Refuted {} -> push model (Transcript.Refuted label)
  VerificationActivity.Checked {} -> push model (Transcript.Verified label)
  VerificationActivity.Unchecked {} -> notice model label
  VerificationActivity.Unverified {} -> push model (Transcript.Failure label)
  VerificationActivity.Abandoned {} -> notice model label
  VerificationActivity.Passed {} ->
    repaired (push model {briefing = Nothing} (Transcript.Verified label)) Repair.Fixed
  VerificationActivity.Broken {} ->
    repaired (push model {briefing} (Transcript.Failure label)) Repair.Broke
  VerificationActivity.Overran {} ->
    repaired (push model {briefing} (Transcript.Failure label)) Repair.Halted
  VerificationActivity.Unrefuted {} -> push model (Transcript.Verified label)
  VerificationActivity.Countered {} ->
    push model {briefing = PropertyTest.briefing reported} (Transcript.Refuted label)
  VerificationActivity.Untested {} -> push model (Transcript.Failure label)
  where
    label = Render.verification reported
    briefing = ProjectCheck.briefing reported

agentEvent :: Model -> Event -> Model
agentEvent model = \case
  Event.Text "" -> model
  Event.Text delta -> appendText model delta
  Event.Tool reported -> showTool model reported
  Event.Status message -> notice model message
  event@Event.Authorization {} -> maybe model (notice model) (Render.event event)
  Event.Verification reported -> verificationEvent model reported
  Event.Session _ -> model

dialogOf :: Interaction.Request -> Dialog
dialogOf = \case
  Interaction.Questions remaining -> Questions {remaining, answers = []}
  request -> Permission request

asked :: Model -> Interaction.Request -> (Model, [Action])
asked model request =
  ( model
      { editor = Editor.empty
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
    | owed -> listed shown
    | otherwise -> repaired shown Repair.Stalled
    where
      streamed = model.reply /= Silent
      owed = model.touched && isJust model.check
      answered =
        model
          { conversation
          , reply = closeReply model.reply
          , owed
          , touched = False
          , changed = []
          }
      shown
        | streamed || Text.null completion.text = answered
        | otherwise =
            push answered (Transcript.Assistant (options model).replyFormat completion.text)
      listed current = case model.changed of
        [] -> current
        paths -> notice current ("Files changed in this turn: " <> Render.files paths)
  Left reason ->
    reportError
      (halted model) {reply = closeReply model.reply, touched = False, changed = []}
      reason

given :: Statement -> Text
given = maybe "" ((<> "\n\n") . Definitions.toText) . Statement.definitions

verificationFinished :: Model -> Either Error (Conversation, Outcome) -> Model
verificationFinished model = \case
  Left reason -> reportError settled reason
  Right (conversation, outcome) -> case outcome of
    Verification.Proved {statement, proof} ->
      continued
        { proved = Just (given statement <> Statement.toText statement, Proof.toText proof)
        }
    Verification.Refuted {statement, proof} ->
      continued
        { proved =
            Just
              ( given statement <> "¬ (" <> Statement.toText statement <> ")"
              , Proof.toText proof
              )
        }
    Verification.Failed reason -> reportError continued reason
    Verification.Unverified {} -> continued
    Verification.Abandoned _ -> continued
    where
      continued = settled {conversation}
  where
    settled = model {reply = closeReply model.reply}

propertyFinished :: Model -> Either Error Conversation -> Model
propertyFinished model = \case
  Left reason -> reportError settled reason
  Right conversation -> settled {conversation}
  where
    settled = model {reply = closeReply model.reply, touched = False, changed = []}

directoryChanged :: Model -> Either Error Text -> Model
directoryChanged model = \case
  Left reason -> reportError model reason
  Right directory
    | directory == model.directory -> notice model ("Already working in " <> directory)
    | otherwise ->
        notice
          (halted model)
            { directory
            , conversation = Conversation.reset model.conversation
            , names = ToolNames.empty
            , touched = False
            , changed = []
            , owed = False
            , briefing = Nothing
            }
          (workingIn directory <> "; started a new session.")

resized :: Model -> (Int, Int) -> Model
resized model size =
  model
    { size
    , transcript = Layout.resize model.layoutMap model.transcript (layoutWidth size)
    }

update :: Model -> Message -> (Model, [Action])
update model = \case
  Key pressed modifiers -> key model pressed modifiers
  Pasted text -> (pasted model text, [])
  Wheel rows -> (wheel model rows, [])
  HistoryLoaded provider items
    | provider == model.provider -> (model {history = items, recall = Nothing}, [])
    | otherwise -> (model, [])
  HistoryFailed reason -> (failure model reason, [])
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
  VerificationFinished result -> (verificationFinished model result, [])
  CheckFinished result -> (either (reportError (halted model)) (const model) result, [])
  PropertyFinished result -> (propertyFinished model result, [])
  DirectoryChanged result -> (directoryChanged model result, [])
  Finished -> case (model.owed, model.check, model.mend) of
    (True, Just command, _) ->
      begin settled {owed = False} "Running the project check" [RunCheck command]
    (_, Just command, Just (attempt, limit)) -> mended settled command attempt limit
    _ -> ((halted settled) {phase = Idle, owed = False}, [])
    where
      closed = closeDialog model
      settled = closed {reply = closeReply closed.reply}
