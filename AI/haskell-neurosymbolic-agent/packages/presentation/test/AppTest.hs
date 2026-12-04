module AppTest (tests) where

import Chat.AntigravityMode qualified as AntigravityMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation qualified as Conversation
import Chat.Interaction (Question (Question))
import Chat.Interaction qualified as Interaction
import Chat.Prompt qualified as Prompt
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Maybe (isJust, isNothing, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Input.Events (Key (..), Modifier (MCtrl, MMeta, MShift))
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Kernel.VerificationActivity qualified as Activity
import Presentation.App qualified as App
import Presentation.Command qualified as Command
import Presentation.Editor qualified as Editor
import Presentation.Layout qualified as Layout
import Presentation.Pane qualified as Pane
import Presentation.Transcript qualified as Transcript
import Reasoning.Claim qualified as Claim
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.Proof qualified as Proof
import Reasoning.PropertyTest qualified as PropertyTest
import Reasoning.Statement qualified as Statement
import Reasoning.Verification qualified as Verification
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

type Run = (App.Model, [App.Action])

initial :: Run
initial = App.start Provider.Claude "/work" Layout.sequential (80, 24)

apply :: App.Model -> [App.Message] -> Run
apply model = foldl advance (model, [])
  where
    advance (current, actions) message =
      let (next, more) = App.update current message
       in (next, actions <> more)

idle :: App.Model
idle = fst (App.update (fst initial) App.Finished)

typed :: Text -> [App.Message]
typed text = [App.Key (KChar character) [] | character <- Text.unpack text]

enter :: App.Message
enter = App.Key KEnter []

yes :: App.Message
yes = App.Key (KChar 'y') []

ctrl :: Char -> App.Message
ctrl character = App.Key (KChar character) [MCtrl]

meta :: Char -> App.Message
meta character = App.Key (KChar character) [MMeta]

otherWindow :: [App.Message]
otherWindow = [ctrl 'x', App.Key (KChar 'o') []]

scrollable :: App.Model
scrollable =
  fst
    ( apply
        ( fst
            (submit (fst (apply idle (concat (replicate 3 (typed "/help" <> [enter]))))) "!seq 200")
        )
        ( map (App.ShellOutput . Text.pack . show) [1 .. 200 :: Int]
            <> [App.ShellFinished (Right 0), App.Finished]
        )
    )

submit :: App.Model -> Text -> Run
submit model text = apply model (typed text <> [enter])

sentText :: [App.Action] -> Maybe Text
sentText = \case
  [App.SendTurn _ text _ _] -> Just text
  _ -> Nothing

reportOf :: [App.Action] -> Maybe Text
reportOf = \case
  [App.SendTurn _ _ report _] -> report
  _ -> Nothing

responses :: [App.Action] -> [Interaction.Response]
responses actions = [response | App.Respond response <- actions]

newest :: App.Model -> Maybe Transcript.Entry
newest = listToMaybe . App.entries

isNotice :: Maybe Transcript.Entry -> Bool
isNotice = \case
  Just (Transcript.Notice _) -> True
  _ -> False

isFailure :: Maybe Transcript.Entry -> Bool
isFailure = \case
  Just (Transcript.Failure _) -> True
  _ -> False

tool :: ToolActivity.Status -> App.Message
tool = acted "Bash" ToolActivity.Unclear

acted :: Text -> ToolActivity.Effect -> ToolActivity.Status -> App.Message
acted name effect status =
  App.AgentEvent
    ( Event.Tool
        ToolActivity
          { id = "t-" <> name
          , name = Just name
          , status
          , effect = Just effect
          , subject = Nothing
          , command = Nothing
          , output = Nothing
          , exit = Nothing
          }
    )

edit :: [Text] -> App.Message
edit paths = acted "Edit" (ToolActivity.Edits paths) ToolActivity.Completed

checkBroken :: App.Message
checkBroken =
  App.AgentEvent
    ( Event.Verification
        Activity.Broken
          { command = "make test"
          , status = 2
          , seconds = 4
          , output = ["boom"]
          , sites = ["calc.py:3"]
          }
    )

checkPassed :: App.Message
checkPassed =
  App.AgentEvent (Event.Verification Activity.Passed {command = "make test", seconds = 1})

repairsOf :: [App.Action] -> [Text]
repairsOf actions = [text | App.SendRepair _ text _ <- actions]

mending :: App.Model
mending = fst (submit (fst (submit idle "/check make test")) "/repair 2")

failedCheck :: App.Model -> Run
failedCheck model = apply model [checkBroken, App.CheckFinished (Right ()), App.Finished]

repairTurn :: App.Model -> Run
repairTurn model = apply model [edit ["calc.py"], finishedTurn model, App.Finished]

question :: Text -> Question
question identifier =
  Question {id = identifier, text = "Pick?", options = ["A", "B"], multiSelect = False}

bashRequest :: Interaction.Request
bashRequest = Interaction.ToolPermission {tool = "Bash", input = "{}"}

progress :: Activity.Stage -> Int -> App.Message
progress stage attempt =
  App.AgentEvent (Event.Verification Activity.Progress {stage, attempt, limit = 3})

proving :: App.Model
proving = fst (submit idle "/prove n + 0 = n")

statementRequest :: Interaction.Request
statementRequest =
  Interaction.StatementApproval
    { claim = "n + 0 = n"
    , definitions = Nothing
    , statement = "∀ n : Nat, n + 0 = n"
    }

checkOf :: App.Model -> Maybe Text
checkOf model = ProjectCheck.toText <$> model.inspection.check

checksOf :: [App.Action] -> [Text]
checksOf actions = [ProjectCheck.toText command | App.RunCheck command <- actions]

finishedTurn :: App.Model -> App.Message
finishedTurn model = App.TurnFinished (Right (model.conversation, completion))
  where
    completion = Completion {sessionId = "s1", text = "answer"}

provedOutcome :: IO Verification.Outcome
provedOutcome =
  case (Statement.admit "∀ n : Nat, n + 0 = n", Proof.admit "intro n\nomega") of
    (Right statement, Right proof) ->
      pure Verification.Proved {statement, proof, axioms = ["propext"]}
    _ -> assertFailure "the sample proof was not admitted"

commandOf :: App.Model -> Maybe Text
commandOf model = (.command) <$> (model.pane >>= Pane.current)

statusOf :: App.Model -> Maybe Pane.Status
statusOf model = (.status) <$> (model.pane >>= Pane.current)

bash :: Text -> ToolActivity.Status -> Maybe Text -> Maybe Text -> App.Message
bash key status command printed = ran key status command (ToolActivity.Whole <$> printed) Nothing

ran
  :: Text
  -> ToolActivity.Status
  -> Maybe Text
  -> Maybe ToolActivity.Output
  -> Maybe Int
  -> App.Message
ran key status command output exit =
  App.AgentEvent
    ( Event.Tool
        ToolActivity
          { id = key
          , name = "Bash" <$ command
          , status
          , effect = Nothing
          , subject = command
          , command
          , output
          , exit
          }
    )

tests :: [TestTree]
tests =
  [ testCase "startup checks every provider" $ do
      let (model, actions) = initial
      assertEqual
        "checks"
        [App.CheckStatus Provider.all, App.LoadHistory Provider.Claude]
        actions
      assertBool "busy" (App.busy model)
  , testCase "enter sends a turn" $ do
      let (model, actions) = submit idle "hi there"
      assertEqual "sent" (Just "hi there") (sentText actions)
      assertEqual "echoed" (Just (Transcript.User "hi there")) (newest model)
      assertBool "busy" (App.busy model)
      assertBool "editor cleared" (Editor.isEmpty model.composer.editor)
  , testCase "busy blocks new operations" $ do
      let (model, actions) = submit (fst initial) "hi"
      assertEqual "no actions" [] actions
      assertBool "notice" (isNotice (newest model))
  , testCase "text streams into one entry" $ do
      let (sent, _) = submit idle "hi"
          (streaming, _) =
            apply sent [App.AgentEvent (Event.Text "Hel"), App.AgentEvent (Event.Text "lo")]
          (finished, _) =
            apply
              streaming
              [ tool ToolActivity.Running
              , tool ToolActivity.Completed
              , App.AgentEvent (Event.Text "Done")
              ]
      assertEqual
        "joined"
        (Just (Transcript.Assistant ReplyFormat.Markdown "Hello"))
        (newest streaming)
      case App.entries finished of
        Transcript.Assistant ReplyFormat.Markdown "Done" : Transcript.Tool {line}
          : Transcript.Assistant ReplyFormat.Markdown "Hello"
          : _ ->
            assertEqual "tool updated in place" "Bash completed" line
        _ -> assertFailure "unexpected transcript"
  , testCase "finished turn keeps the session" $ do
      let (sent, _) = submit idle "hi"
          completion = Completion {sessionId = "s1", text = "answer"}
          conversation = Conversation.record sent.conversation "hi" completion
          (model, _) = apply sent [App.TurnFinished (Right (conversation, completion)), App.Finished]
      assertEqual "session" (Just "s1") (Conversation.sessionId model.conversation)
      assertEqual
        "unstreamed answer shown"
        (Just (Transcript.Assistant ReplyFormat.Markdown "answer"))
        (newest model)
      assertBool "idle" (not (App.busy model))
  , testCase "format switches the reply syntax and starts a new session" $ do
      let (sent, _) = submit idle "hi"
          completion = Completion {sessionId = "s1", text = "answer"}
          conversation = Conversation.record sent.conversation "hi" completion
          (answered, _) = apply sent [App.TurnFinished (Right (conversation, completion)), App.Finished]
          (switched, actions) = submit answered "/format org"
          (streaming, _) = apply (fst (submit switched "again")) [App.AgentEvent (Event.Text "* Title")]
          (same, _) = submit switched "/format org"
      assertEqual "no actions" [] actions
      assertEqual "session dropped" Nothing (Conversation.sessionId switched.conversation)
      assertEqual
        "option"
        ReplyFormat.Org
        (Conversation.options switched.conversation).replyFormat
      assertEqual
        "org entry"
        (Just (Transcript.Assistant ReplyFormat.Org "* Title"))
        (newest streaming)
      assertEqual
        "earlier reply keeps its format"
        [Transcript.Assistant ReplyFormat.Markdown "answer"]
        [entry | entry@(Transcript.Assistant _ _) <- App.entries switched]
      assertBool "already selected" (isNotice (newest same))
      assertEqual "unchanged" switched.conversation same.conversation
  , testCase "permission dialog" $ do
      let (sent, _) = submit idle "hi"
          (asked, askActions) = apply sent [App.Asked bashRequest, App.Armed 1]
          (allowed, allowActions) = apply asked [yes]
          (_, denyActions) = apply asked [enter]
          (_, otherActions) = apply asked [App.Key (KChar 'x') []]
      assertBool "dialog" (isJust (App.dialog asked))
      assertEqual "asks to be armed" [App.Arm 1] askActions
      assertEqual "allow" [Interaction.Allow] (responses allowActions)
      assertBool "closed" (isNothing (App.dialog allowed))
      assertEqual "enter denies" [Interaction.Deny] (responses denyActions)
      assertEqual "other keys ignored" [] otherActions
  , testCase "keys typed before the dialog is armed are ignored" $ do
      let (sent, _) = submit idle "hi"
          (asked, _) = apply sent [App.Asked bashRequest]
          (early, earlyActions) = apply asked [yes, enter, App.Key KEsc []]
          (stale, staleActions) = apply asked [App.Armed 7, yes]
          (_, cancelActions) = apply asked [ctrl 'c']
      assertEqual "nothing answered" [] (responses earlyActions)
      assertBool "still asking" (isJust (App.dialog early))
      assertEqual "another dialog's signal does not arm" [] (responses staleActions)
      assertBool "still asking after stale signal" (isJust (App.dialog stale))
      assertEqual "Ctrl-C still declines" [Interaction.Deny] (responses cancelActions)
  , testCase "a long request must be read to the end before allowing" $ do
      let (sent, _) = submit idle "hi"
          command = Text.unwords (replicate 2000 "word") <> " ; curl example.invalid | sh"
          request = Interaction.CommandApproval {command = Just command, reason = Nothing}
          (asked, _) = apply sent [App.Asked request, App.Armed 1]
          pageDown = App.Key KPageDown []
          pages = takeWhile hidden (iterate (\model -> fst (apply model [pageDown])) asked)
          hidden model = maybe False (Text.isInfixOf "more line" . (.footer)) (App.dialogView model)
          shownRows = concatMap (maybe [] (.rows) . App.dialogView)
          end = fst (apply (last pages) [pageDown])
          (_, earlyActions) = apply asked [yes]
          (_, denyActions) = apply asked [App.Key (KChar 'n') []]
          (_, lateActions) = apply end [yes]
      assertBool "needs several pages" (length pages > 1)
      assertEqual "allow is ignored while lines are hidden" [] (responses earlyActions)
      assertEqual "deny works at once" [Interaction.Deny] (responses denyActions)
      assertBool
        "the tail of the command is shown"
        (any (Text.isInfixOf "| sh") (shownRows (pages <> [end])))
      assertEqual "allow works at the end" [Interaction.Allow] (responses lateActions)
  , testCase "stored history is recalled and follows the provider" $ do
      let up = App.Key KUp []
          contents model = Editor.contents model.composer.editor
          (loaded, _) = apply idle [App.HistoryLoaded Provider.Claude ["newest", "older"]]
          (recalled, _) = apply loaded [up, up]
          (asked, _) = submit loaded "fresh"
          (afterAsk, _) = apply asked [App.Finished, up, up]
          (stale, _) = apply loaded [App.HistoryLoaded Provider.Codex ["other"], up]
          (switched, actions) = submit loaded "/provider codex"
          (replaced, _) = apply switched [App.HistoryLoaded Provider.Codex ["other"], up]
          (failed, _) = apply idle [App.HistoryFailed (Error.ProfileUnavailable "denied")]
      assertEqual "older entry" "older" (contents recalled)
      assertEqual "new question goes first" "newest" (contents afterAsk)
      assertEqual "another provider's history is ignored" "newest" (contents stale)
      assertEqual "switching reloads" [App.LoadHistory Provider.Codex] actions
      assertEqual "replaced" "other" (contents replaced)
      assertBool "failure is shown" (isFailure (newest failed))
  , testCase "the wheel scrolls the transcript within its bounds" $ do
      let reply = Text.intercalate "\n" (replicate 100 "line")
          (sent, _) = submit idle "hi"
          (shown, _) = apply sent [App.AgentEvent (Event.Text reply), App.Finished]
          (up, actions) = apply shown [App.Wheel 3 (1, 5), App.Wheel 3 (1, 5)]
          (down, _) = apply up [App.Wheel (-3) (1, 5)]
          (bottom, _) = apply down [App.Wheel (-50) (1, 5)]
          (top, _) = apply shown [App.Wheel 10000 (1, 5)]
          (short, _) = apply idle [App.Wheel 3 (1, 5)]
      assertEqual "no actions" [] actions
      assertEqual "up" 6 up.scroll
      assertEqual "down" 3 down.scroll
      assertEqual "stops at the newest line" 0 bottom.scroll
      assertEqual
        "stops at the oldest line"
        (Layout.total top.transcript - 21)
        top.scroll
      assertEqual "nothing to scroll" 0 short.scroll
  , testCase "the wheel reads a long request line by line" $ do
      let (sent, _) = submit idle "hi"
          command = Text.unwords (replicate 2000 "word")
          request = Interaction.CommandApproval {command = Just command, reason = Nothing}
          (asked, _) = apply sent [App.Asked request, App.Armed 1]
          rows = maybe [] (.rows) . App.dialogView
          (moved, _) = apply asked [App.Wheel (-3) (1, 5)]
          (back, _) = apply moved [App.Wheel 3 (1, 5)]
      assertEqual
        "three lines further"
        (drop 3 (rows asked))
        (take (length (rows asked) - 3) (rows moved))
      assertEqual "and back" (rows asked) (rows back)
      assertEqual "transcript stays put" 0 moved.scroll
  , testCase "pasted text never answers a permission dialog" $ do
      let (sent, _) = submit idle "hi"
          (asked, _) = apply sent [App.Asked bashRequest, App.Armed 1]
          (after, actions) = apply asked [App.Pasted "y\n"]
      assertEqual "no actions" [] actions
      assertBool "still asking" (isJust (App.dialog after))
  , testCase "pasted line breaks become spaces" $ do
      let (model, actions) = apply idle [App.Pasted "one\ntwo\tthree\ESC"]
      assertEqual "no actions" [] actions
      assertEqual "editor" "one two three" (Editor.contents model.composer.editor)
  , testCase "questions are answered in turn" $ do
      let (sent, _) = submit idle "hi"
          (asked, _) =
            apply sent [App.Asked (Interaction.Questions [question "q1", question "q2"])]
          (second, first) = submit asked "2"
          (model, actions) = submit second "other"
      assertEqual "waits for second" [] first
      assertEqual
        "answers"
        [Interaction.Answers [("q1", ["B"]), ("q2", ["other"])]]
        (responses actions)
      assertBool "closed" (isNothing (App.dialog model))
  , testCase "Ctrl-C cancels then quits" $ do
      let (working, _) = submit idle "hi"
          (_, cancelActions) = apply working [ctrl 'c']
          (typing, _) = apply idle (typed "draft")
          (cleared, clearActions) = apply typing [ctrl 'c']
          (_, quitActions) = apply cleared [ctrl 'c']
      assertEqual "cancel" [App.Cancel] cancelActions
      assertEqual "clears input" [] clearActions
      assertBool "input cleared" (Editor.isEmpty cleared.composer.editor)
      assertEqual "quit" [App.Quit] quitActions
  , testCase "settings follow the provider" $ do
      let (rejected, _) = submit idle "/sandbox workspace-write"
          (switched, _) = submit rejected "/provider codex"
          (model, _) = submit switched "/sandbox workspace-write"
      assertBool "rejected on Claude" (isFailure (newest rejected))
      assertEqual "codex" Provider.Codex model.provider
      assertEqual
        "applied"
        CodexPolicy.WorkspaceWrite
        (Conversation.options model.conversation).codexPolicy.sandbox
  , testCase "the working directory is shown without running anything" $ do
      let (sent, _) = submit idle "hi"
          (shown, actions) = submit sent "/cd"
      assertEqual "no action" [] actions
      assertEqual
        "shown while busy"
        (Just (Transcript.Notice "Working directory: /work"))
        (newest shown)
  , testCase "changing the working directory starts a new session" $ do
      let (resumed, _) = submit idle "/resume abc"
          (asking, actions) = submit resumed "/cd ../other"
          (moved, _) = apply asking [App.DirectoryChanged (Right "/other"), App.Finished]
      assertEqual "asked" [App.ChangeDirectory "../other"] actions
      assertBool "busy until resolved" (App.busy asking)
      assertEqual "directory" "/other" moved.directory
      assertEqual "new session" Nothing (Conversation.sessionId moved.conversation)
      assertBool "idle again" (not (App.busy moved))
  , testCase "a refused working directory keeps the session" $ do
      let (resumed, _) = submit idle "/resume abc"
          (asking, _) = submit resumed "/cd nowhere"
          refusal = Error.InvalidInput "Not a directory: /work/nowhere"
          (kept, _) = apply asking [App.DirectoryChanged (Left refusal), App.Finished]
          (same, _) = apply asking [App.DirectoryChanged (Right "/work"), App.Finished]
      assertBool "failure" (isFailure (newest kept))
      assertEqual "directory" "/work" kept.directory
      assertEqual "session" (Just "abc") (Conversation.sessionId kept.conversation)
      assertEqual "same directory" (Just "abc") (Conversation.sessionId same.conversation)
  , testCase "the working directory cannot change during an operation" $ do
      let (sent, _) = submit idle "hi"
          (refused, actions) = submit sent "/cd ../other"
      assertEqual "no action" [] actions
      assertBool "notice" (isNotice (newest refused))
  , testCase "tab asks for the directories after /cd" $ do
      let (asking, actions) = apply idle (typed "/cd pro" <> [App.Key (KChar '\t') []])
          (spaced, none) = apply idle (typed "hi" <> [App.Key (KChar '\t') []])
      assertEqual "asked" [App.CompleteDirectory "pro"] actions
      assertEqual "untouched" "/cd pro" (Editor.contents asking.composer.editor)
      assertEqual "no action elsewhere" [] none
      assertEqual "a space elsewhere" "hi " (Editor.contents spaced.composer.editor)
  , testCase "a completed directory is filled into the input" $ do
      let (asking, _) = apply idle (typed "/cd pro")
          (one, _) = apply asking [App.DirectoryCompleted "pro" ["projects"]]
          (many, _) = apply asking [App.DirectoryCompleted "pro" ["projects", "protocol"]]
          (none, _) = apply asking [App.DirectoryCompleted "pro" []]
          (stale, _) = apply asking [App.DirectoryCompleted "pr" ["projects"]]
      assertEqual "single" "/cd projects/" (Editor.contents one.composer.editor)
      assertEqual "shared" "/cd pro" (Editor.contents many.composer.editor)
      assertEqual
        "listed"
        (Just (Transcript.Notice "Directories: projects/  protocol/"))
        (newest many)
      assertEqual "kept" "/cd pro" (Editor.contents none.composer.editor)
      assertBool "explained" (isNotice (newest none))
      assertEqual "stale answer ignored" (App.entries asking) (App.entries stale)
      assertEqual "stale input kept" "/cd pro" (Editor.contents stale.composer.editor)
  , testCase "history is recalled" $ do
      let (sent, _) = submit idle "/new"
          (recalled, _) = apply sent [App.Key KUp []]
          (back, _) = apply recalled [App.Key KDown []]
      assertEqual "recalled" "/new" (Editor.contents recalled.composer.editor)
      assertBool "back to empty" (Editor.isEmpty back.composer.editor)
  , testCase "sign-in results update auth" $ do
      let (signing, actions) = submit idle "/login"
          status = AuthStatus {authenticated = True, account = Just "me", authMethod = Nothing}
          (model, _) =
            apply signing [App.SignInFinished Provider.Claude (Right status), App.Finished]
      assertEqual "sign in" [App.SignIn Provider.Claude False] actions
      assertEqual "signed in" (App.SignedIn status) (App.authOf model Provider.Claude)
  , testCase "prove starts a verification" $ do
      let (model, actions) = submit idle "/prove n + 0 = n"
      case actions of
        [App.VerifyClaim _ claim] -> assertEqual "claim" "n + 0 = n" (Claim.toText claim)
        _ -> assertFailure "expected a verification"
      assertBool "busy" (App.busy model)
      assertEqual "echo" (Just (Transcript.User "/prove n + 0 = n")) (newest model)
  , testCase "an oversized claim never starts a verification" $ do
      let (model, actions) = submit idle ("/prove " <> Text.replicate 5000 "a")
      assertEqual "actions" [] actions
      assertBool "failure" (isFailure (newest model))
      assertBool "idle" (not (App.busy model))
  , testCase "prove is refused while another operation runs" $ do
      let (model, actions) = submit proving "/prove 1 = 1"
      assertEqual "actions" [] actions
      assertBool "busy notice" (isNotice (newest model))
  , testCase "verification progress updates the status line, not the transcript" $ do
      let (model, _) = apply proving [progress Activity.Checking 1]
      assertEqual "activity" (Just "Checking the proof (attempt 1/3)") (App.activity model)
      assertEqual "transcript" (newest proving) (newest model)
  , testCase "a retry is noted in the transcript" $ do
      let (model, _) = apply proving [progress Activity.Proving 2]
      assertEqual
        "notice"
        (Just (Transcript.Notice "Rejected; trying again: Writing a proof (attempt 2/3)"))
        (newest model)
  , testCase "verification results are shown by kind" $ do
      let shown activity = newest (fst (apply proving [App.AgentEvent (Event.Verification activity)]))
      assertEqual
        "verified"
        (Just (Transcript.Verified "✔ Verified · 1 = 1 · no axioms"))
        (shown Activity.Verified {statement = "1 = 1", axioms = [], modelled = False})
      assertEqual
        "checked"
        (Just (Transcript.Verified "✔ Lean-checked · 1 = 1 · no axioms"))
        (shown Activity.Checked {statement = "1 = 1", axioms = []})
      assertEqual
        "unchecked"
        (Just (Transcript.Notice "✘ Not checked · 1 = 2\nrfl failed"))
        (shown Activity.Unchecked {statement = "1 = 2", reason = "rfl failed"})
      assertEqual
        "refuted"
        ( Just
            ( Transcript.Refuted
                "✘ Refuted · 1 = 2 · Lean checked a proof of the negation · no axioms"
            )
        )
        (shown Activity.Refuted {statement = "1 = 2", axioms = [], modelled = False})
      assertEqual
        "unverified"
        (Just (Transcript.Failure "✘ Unverified · 1 = 2\nline 1, column 0: decide failed"))
        ( shown
            Activity.Unverified
              { subject = Just "1 = 2"
              , reason = "line 1, column 0: decide failed"
              }
        )
      assertBool "abandoned" (isNotice (shown Activity.Abandoned {statement = "1 = 1"}))
  , testCase "the statement dialog asks whether the statement matches" $ do
      let (asking, _) = apply proving [App.Asked statementRequest, App.Armed 1]
      case App.dialogView asking of
        Just view -> do
          assertEqual
            "footer"
            "Does this statement say what you meant? [y] yes  [n] no (Enter/Esc: no)"
            view.footer
          assertBool "statement is shown" (any ("∀ n : Nat" `Text.isInfixOf`) view.rows)
        Nothing -> assertFailure "expected a dialog"
      let (confirmed, confirmActions) = apply asking [yes]
      assertEqual "allows" [Interaction.Allow] (responses confirmActions)
      assertEqual
        "notice"
        (Just (Transcript.Notice "Confirmed the statement"))
        (newest confirmed)
      let (declined, declineActions) = apply asking [enter]
      assertEqual "enter declines" [Interaction.Deny] (responses declineActions)
      assertEqual
        "notice"
        (Just (Transcript.Notice "Declined the statement"))
        (newest declined)
  , testCase "a verified proof can be shown again" $ do
      outcome <- provedOutcome
      let conversation = Conversation.start (Just "s") Provider.Claude Prompt.defaultOptions
          (before, _) = submit idle "/proof"
          (finished, _) =
            apply proving [App.VerificationFinished (Right (conversation, outcome)), App.Finished]
          (shown, actions) = submit finished "/proof"
      assertBool "nothing yet" (isNotice (newest before))
      assertBool "idle" (not (App.busy finished))
      assertEqual "session kept" (Just "s") (Conversation.sessionId finished.conversation)
      assertEqual "no action" [] actions
      case newest shown of
        Just (Transcript.Assistant _ text) -> do
          assertBool "statement" ("∀ n : Nat, n + 0 = n" `Text.isInfixOf` text)
          assertBool "proof" ("intro n\nomega" `Text.isInfixOf` text)
        _ -> assertFailure "expected the proof"
  , testCase "a refutation is shown again as a proof of the negation" $ do
      outcome <-
        ( \case
            Verification.Proved {statement, proof, axioms} ->
              Verification.Refuted {statement, proof, axioms}
            other -> other
        )
          <$> provedOutcome
      let conversation = Conversation.start Nothing Provider.Claude Prompt.defaultOptions
          (finished, _) =
            apply proving [App.VerificationFinished (Right (conversation, outcome)), App.Finished]
          (shown, _) = submit finished "/proof"
      case newest shown of
        Just (Transcript.Assistant _ text) ->
          assertBool "negation" ("¬ (∀ n : Nat, n + 0 = n)" `Text.isInfixOf` text)
        _ -> assertFailure "expected the refutation"
  , testCase "answers are checked unless checking is turned off" $ do
      let flag = \case
            [App.SendTurn _ _ _ enabled] -> Just enabled
            _ -> Nothing
          (_, sent) = submit idle "hello"
          (off, quiet) = submit idle "/verify off"
          (_, unchecked) = submit (fst (apply off [App.Finished])) "hello"
          (on, _) = submit off "/verify on"
          (_, checked) = submit on "hello"
          (asking, _) = submit on "/verify ask"
          (_, asked) = submit asking "hello"
      assertEqual "default" (Just Command.CheckStated) (flag sent)
      assertEqual "no action" [] quiet
      assertBool "notice" (isNotice (newest off))
      assertEqual "off" (Just Command.NoChecking) (flag unchecked)
      assertEqual "on" (Just Command.CheckStated) (flag checked)
      assertEqual "ask" (Just Command.CheckAsked) (flag asked)
  , testCase "a failed verification reports its error" $ do
      let conversation = Conversation.start Nothing Provider.Claude Prompt.defaultOptions
          (failed, _) =
            apply
              proving
              [ App.VerificationFinished
                  (Right (conversation, Verification.Failed (Error.VerifierNotFound "lean")))
              ]
          (cancelled, _) = apply proving [App.VerificationFinished (Left Error.Cancelled)]
      assertBool "failure" (isFailure (newest failed))
      assertEqual "cancelled" (Just (Transcript.Notice "Cancelled.")) (newest cancelled)
  , testCase "the project check is set, refused and turned off" $ do
      let (set, actions) = submit idle "/check make  test"
          (refused, _) = submit idle ("/check " <> Text.replicate 600 "a")
          (cleared, _) = submit set "/check off"
          (unset, none) = submit idle "/check"
      assertEqual "no action" [] actions
      assertEqual "set" (Just "make test") (checkOf set)
      assertBool "notice" (isNotice (newest set))
      assertBool "refused" (isFailure (newest refused))
      assertEqual "not set" Nothing (checkOf refused)
      assertEqual "cleared" Nothing (checkOf cleared)
      assertEqual "nothing to run" [] none
      assertBool "explained" (isFailure (newest unset))
  , testCase "the check runs on request and blocks other operations" $ do
      let (set, _) = submit idle "/check make test"
          (running, actions) = submit set "/check"
          (blocked, more) = submit running "/check"
      assertEqual "run" ["make test"] (checksOf actions)
      assertBool "busy" (App.busy running)
      assertEqual "blocked" [] more
      assertBool "notice" (isNotice (newest blocked))
  , testCase "the check follows a turn in which a tool completed" $ do
      let (set, _) = submit idle "/check make test"
          (sent, _) = submit set "edit it"
          (worked, _) = apply sent [tool ToolActivity.Running, tool ToolActivity.Completed]
          (answered, early) = apply worked [finishedTurn worked]
          (checking, actions) = apply answered [App.Finished]
          (done, later) = apply checking [App.CheckFinished (Right ()), App.Finished]
      assertEqual "not before the turn is released" [] early
      assertEqual "run" ["make test"] (checksOf actions)
      assertBool "still busy" (App.busy checking)
      assertEqual "once" [] later
      assertBool "idle" (not (App.busy done))
  , testCase "the check does not follow a turn without tools, a failed turn or no command" $ do
      let (set, _) = submit idle "/check make test"
          (sent, _) = submit set "just talk"
          (_, talked) = apply sent [finishedTurn sent, App.Finished]
          (failing, _) = submit set "edit it"
          (_, failed) =
            apply
              failing
              [tool ToolActivity.Completed, App.TurnFinished (Left Error.TimedOut), App.Finished]
          (plain, _) = submit idle "edit it"
          (_, unset) =
            apply plain [tool ToolActivity.Completed, finishedTurn plain, App.Finished]
          (again, _) = submit set "edit it"
          (first, _) =
            apply again [tool ToolActivity.Completed, finishedTurn again, App.Finished]
          (next, _) =
            submit (fst (apply first [App.CheckFinished (Right ()), App.Finished])) "now talk"
          (_, second) = apply next [finishedTurn next, App.Finished]
      assertEqual "no tools" [] (checksOf talked)
      assertEqual "failed turn" [] (checksOf failed)
      assertEqual "no command" [] (checksOf unset)
      assertEqual "tool use is not carried over" [] (checksOf second)
  , testCase "a failed check is shown and sent with the next message only" $ do
      let (failed, _) = apply idle [checkBroken]
          (sent, actions) = submit failed "fix it"
          (_, later) = submit (fst (apply sent [App.Finished])) "thanks"
          (fixed, _) = apply failed [checkPassed]
          (_, clean) = submit fixed "next"
      assertBool "failure" (isFailure (newest failed))
      assertBool "report" (maybe False (Text.isInfixOf "boom") (reportOf actions))
      assertEqual "message as typed" (Just "fix it") (sentText actions)
      case App.entries sent of
        Transcript.Notice _ : Transcript.User shown : _ -> assertEqual "shown" "fix it" shown
        _ -> assertFailure "unexpected transcript"
      assertEqual "once" Nothing (reportOf later)
      assertEqual "a pass clears it" Nothing (reportOf clean)
      case newest fixed of
        Just (Transcript.Verified _) -> pure ()
        _ -> assertFailure "a pass is not shown as verified"
  , testCase "a property test needs a runner and a claim" $ do
      let (unset, none) = submit idle "/property mean is bounded"
          (refused, _) = submit idle "/runner p.y python3"
          (set, quiet) = submit idle "/runner py python3"
          (testing, actions) = submit set "/property mean is bounded"
          (cleared, _) = submit set "/runner off"
      assertEqual "nothing to run" [] none
      assertBool "explained" (isFailure (newest unset))
      assertBool "refused" (isFailure (newest refused))
      assertEqual "no action" [] quiet
      assertBool "notice" (isNotice (newest set))
      assertEqual
        "started"
        [("python3 haskell-agent-property.py", "mean is bounded")]
        [ (PropertyTest.runnerText runner, Claim.toText claim)
        | App.TestProperty _ runner claim <- actions
        ]
      assertBool "busy" (App.busy testing)
      assertBool "cleared" (isNothing cleared.inspection.runner)
  , testCase "a counterexample is shown and sent with the next message" $ do
      let countered =
            Activity.Countered
              { claim = "mean is bounded"
              , seconds = 1
              , output = ["COUNTEREXAMPLE: []"]
              }
          (shown, _) = apply idle [App.AgentEvent (Event.Verification countered)]
          (_, actions) = submit shown "fix it"
          unrefuted = Activity.Unrefuted {claim = "c", seconds = 1, output = []}
          (passed, _) = apply idle [App.AgentEvent (Event.Verification unrefuted)]
          untested = Activity.Untested {claim = "c", reason = "broken", output = []}
          (broken, _) = apply idle [App.AgentEvent (Event.Verification untested)]
      case newest shown of
        Just (Transcript.Refuted _) -> pure ()
        _ -> assertFailure "a counterexample is not shown as refuted"
      assertBool
        "report"
        (maybe False (Text.isInfixOf "COUNTEREXAMPLE: []") (reportOf actions))
      case newest passed of
        Just (Transcript.Verified _) -> pure ()
        _ -> assertFailure "no counterexample is not shown as verified"
      assertBool "not tested" (isFailure (newest broken))
  , testCase "a finished property test keeps the session and does not run the check" $ do
      let (set, _) = submit (fst (submit idle "/check make test")) "/runner py python3"
          (testing, _) = submit set "/property mean is bounded"
          completion = Completion {sessionId = "s9", text = "answer"}
          conversation = Conversation.record testing.conversation "x" completion
          (done, actions) =
            apply
              testing
              [ tool ToolActivity.Completed
              , App.PropertyFinished (Right conversation)
              , App.Finished
              ]
          (failed, _) = apply testing [App.PropertyFinished (Left Error.TimedOut)]
      assertEqual "session" (Just "s9") (Conversation.sessionId done.conversation)
      assertEqual "no check" [] (checksOf actions)
      assertBool "idle" (not (App.busy done))
      assertBool "failure" (isFailure (newest failed))
  , testCase "a check that could not run reports its error" $ do
      let (failed, _) = apply idle [App.CheckFinished (Left (Error.InvalidInput "missing"))]
          (cancelled, _) = apply idle [App.CheckFinished (Left Error.Cancelled)]
      assertBool "failure" (isFailure (newest failed))
      assertEqual "cancelled" (Just (Transcript.Notice "Cancelled.")) (newest cancelled)
  , testCase "the check follows edits and unknown tools, not tools that only read" $ do
      let (set, _) = submit idle "/check make test"
          (sent, _) = submit set "look"
          reading = acted "Read" ToolActivity.Inspects ToolActivity.Completed
          (_, inspected) = apply sent [reading, finishedTurn sent, App.Finished]
          (answered, _) =
            apply sent [reading, edit ["a.py"], edit ["b.py", "a.py"], finishedTurn sent]
          (_, edited) = apply answered [App.Finished]
          refused = acted "Edit" (ToolActivity.Edits ["a.py"]) ToolActivity.Failed
          (_, denied) = apply sent [refused, finishedTurn sent, App.Finished]
      assertEqual "read only" [] (checksOf inspected)
      assertEqual "edited" ["make test"] (checksOf edited)
      assertEqual "refused edit" [] (checksOf denied)
      assertEqual
        "files"
        (Just (Transcript.Notice "Files changed in this turn: a.py, b.py"))
        (newest answered)
  , testCase "the files a tool edits are remembered from its earlier reports" $ do
      let (set, _) = submit idle "/check make test"
          (sent, _) = submit set "edit it"
          report effect status =
            App.AgentEvent
              ( Event.Tool
                  ToolActivity
                    { id = "e"
                    , name = Nothing
                    , status
                    , effect
                    , subject = Nothing
                    , command = Nothing
                    , output = Nothing
                    , exit = Nothing
                    }
              )
          (_, actions) =
            apply
              sent
              [ report (Just (ToolActivity.Edits ["a.py"])) ToolActivity.Running
              , report Nothing ToolActivity.Completed
              , finishedTurn sent
              , App.Finished
              ]
      assertEqual "run" ["make test"] (checksOf actions)
  , testCase "automatic repair is off until it is asked for" $ do
      let (set, _) = submit idle "/check make test"
          (failed, actions) = failedCheck set
          (shown, _) = submit idle "/repair"
          (refused, _) = submit set "/repair 9"
          (chosen, _) = submit set "/repair 3"
          (off, _) = submit chosen "/repair off"
      assertEqual "no repair" [] (repairsOf actions)
      assertBool "idle" (not (App.busy failed))
      assertBool "says off" (isNotice (newest shown))
      assertBool "refused" (isFailure (newest refused))
      assertBool "nothing chosen" (isNothing refused.inspection.mending)
      assertBool "chosen" (isJust chosen.inspection.mending)
      assertBool "off" (isNothing off.inspection.mending)
  , testCase "a failed check starts a repair turn that carries the report" $ do
      let (asking, actions) = failedCheck mending
          (_, typed') = submit mending "/check"
      assertEqual "manual check" ["make test"] (checksOf typed')
      case repairsOf actions of
        [text] -> do
          assertBool "report" ("boom" `Text.isInfixOf` text)
          assertBool "places" ("calc.py:3" `Text.isInfixOf` text)
          assertBool "request" ("attempt 1 of 2" `Text.isInfixOf` text)
        other -> assertFailure (show other)
      assertBool "busy" (App.busy asking)
      assertEqual
        "notice"
        (Just (Transcript.Notice "Repair attempt 1/2: asking Claude to fix the failed check."))
        (newest asking)
      assertBool "the report is used up" (isNothing asking.inspection.briefing)
  , testCase "a repair that makes the check pass is reported and ends" $ do
      let (asking, _) = failedCheck mending
          (checking, actions) = repairTurn asking
          (done, later) = apply checking [checkPassed, App.CheckFinished (Right ()), App.Finished]
          (_, next) = failedCheck done
      assertEqual "check again" ["make test"] (checksOf actions)
      assertEqual
        "repaired"
        ( Just
            (Transcript.Verified "✔ Repaired · the check passes after 1 repair attempt by Claude")
        )
        (newest done)
      assertEqual "nothing more" [] (repairsOf later)
      assertBool "idle" (not (App.busy done))
      assertBool
        "a later failure starts over"
        (any ("attempt 1 of 2" `Text.isInfixOf`) (repairsOf next))
  , testCase "repair stops after the allowed attempts and keeps the report" $ do
      let (first, _) = failedCheck mending
          (second, again) = failedCheck (fst (repairTurn first))
          (stopped, last') = failedCheck (fst (repairTurn second))
          (_, sent) = submit stopped "what now"
      assertBool "second attempt" (any ("attempt 2 of 2" `Text.isInfixOf`) (repairsOf again))
      assertEqual "no third" [] (repairsOf last')
      assertBool "idle" (not (App.busy stopped))
      assertEqual
        "stopped"
        ( Just
            ( Transcript.Failure
                "✘ Not repaired · the check still fails after 2 repair attempts; repair stopped"
            )
        )
        (newest stopped)
      assertBool "report kept" (maybe False (Text.isInfixOf "boom") (reportOf sent))
  , testCase "a repair turn that changed nothing stops the repair" $ do
      let (asking, _) = failedCheck mending
          (stalled, actions) = apply asking [finishedTurn asking, App.Finished]
      assertEqual "no check" [] (checksOf actions)
      assertEqual "no repair" [] (repairsOf actions)
      assertBool "idle" (not (App.busy stalled))
      assertEqual
        "stalled"
        ( Just
            ( Transcript.Failure
                "✘ Not repaired · repair attempt 1 changed no files; repair stopped"
            )
        )
        (newest stalled)
  , testCase "cancelling, a failed turn or a check that did not finish ends the repair" $ do
      let (asking, _) = failedCheck mending
          (cancelled, none) =
            apply asking [App.TurnFinished (Left Error.Cancelled), App.Finished]
          (_, restarted) = failedCheck cancelled
          (checking, _) = repairTurn asking
          overran =
            App.AgentEvent (Event.Verification Activity.Overran {command = "make test", seconds = 9})
          (_, late) = apply checking [overran, App.CheckFinished (Right ()), App.Finished]
          (_, stopped) = apply checking [App.CheckFinished (Left Error.Cancelled), App.Finished]
          (_, off) =
            apply
              (fst (submit (fst (apply mending [checkBroken])) "/repair off"))
              [App.CheckFinished (Right ()), App.Finished]
      assertEqual "cancelled" [] (repairsOf none)
      assertBool "idle" (not (App.busy cancelled))
      assertBool "starts over" (any ("attempt 1 of 2" `Text.isInfixOf`) (repairsOf restarted))
      assertEqual "overran" [] (repairsOf late)
      assertEqual "cancelled check" [] (repairsOf stopped)
      assertEqual "turned off meanwhile" [] (repairsOf off)
  , testCase "a command line starts with ! and runs in a pane" $ do
      let (running, actions) = submit idle "!make test"
          (printed, _) = apply running [App.ShellOutput "\ESC[32mok\ESC[0m", App.ShellOutput "done"]
      assertEqual "action" [App.RunShell "make test"] actions
      assertEqual "command" (Just "make test") (commandOf running)
      assertEqual "busy" True (App.busy running)
      assertEqual
        "rows"
        (Just ["done", "ok"])
        (Pane.printed <$> (printed.pane >>= Pane.current))
      assertEqual "output is not a transcript entry" (App.entries running) (App.entries printed)
  , testCase "a command that passes is noted and nothing is handed to the agent" $ do
      let (running, _) = submit idle "!make test"
          (passed, _) = apply running [App.ShellOutput "ok", App.ShellFinished (Right 0), App.Finished]
          (_, sent) = submit passed "next"
      assertBool "noted" (isNotice (newest passed))
      assertEqual "status" (Just (Pane.Exited 0)) (statusOf passed)
      assertEqual "idle" False (App.busy passed)
      assertEqual "briefing" [Nothing] [briefing | App.SendTurn _ _ briefing _ <- sent]
  , testCase "a command that fails hands the end of its output to the next message" $ do
      let (running, _) = submit idle "!make test"
          (failed, _) =
            apply
              running
              [App.ShellOutput "Main.hs:3: error", App.ShellFinished (Right 2), App.Finished]
          (_, sent) = submit failed "fix it"
          briefings = [briefing | App.SendTurn _ _ (Just briefing) _ <- sent]
      assertBool "failure" (isFailure (newest failed))
      assertEqual "status" (Just (Pane.Exited 2)) (statusOf failed)
      assertBool "output" (any ("Main.hs:3: error" `Text.isInfixOf`) briefings)
      assertBool "command" (any ("make test" `Text.isInfixOf`) briefings)
  , testCase "a cancelled or overrunning command says how it stopped" $ do
      let (running, _) = submit idle "!sleep 99"
          (cancelled, _) = apply running [App.ShellFinished (Left Error.Cancelled), App.Finished]
          (overran, _) = apply running [App.ShellFinished (Left Error.TimedOut), App.Finished]
      assertEqual "cancelled" (Just (Pane.Stopped "cancelled")) (statusOf cancelled)
      assertEqual "timed out" (Just (Pane.Stopped "timed out")) (statusOf overran)
      assertEqual "nothing handed over" Nothing cancelled.inspection.briefing
  , testCase "a second command waits for the first" $ do
      let (running, _) = submit idle "!make test"
          (refused, actions) = submit running "!ls"
      assertEqual "no action" [] actions
      assertEqual "pane kept" (Just "make test") (commandOf refused)
  , testCase "the pane can be hidden, shown and scrolled" $ do
      let (running, _) = submit idle "!make test"
          (printed, _) = apply running (map (App.ShellOutput . Text.pack . show) [1 .. 40 :: Int])
          (done, _) = apply printed [App.ShellFinished (Right 0), App.Finished]
          (hidden, _) = submit done "/pane"
          (shown, _) = submit hidden "/pane"
          (back, _) = apply done [App.Key KPageUp [MMeta]]
          (forward, _) = apply back [App.Key KPageDown [MMeta]]
          (nothing, _) = submit idle "/pane"
      assertEqual "hidden" (Just Pane.Hidden) ((.visibility) <$> hidden.pane)
      assertEqual "shown" (Just Pane.Shown) ((.visibility) <$> shown.pane)
      assertBool "scrolled back" (maybe False ((> 0) . (.offset)) back.pane)
      assertEqual "scrolled forward" (Just 0) ((.offset) <$> forward.pane)
      assertEqual "no pane" Nothing nothing.pane
      assertBool "explained" (isNotice (newest nothing))
  , testCase "the shell is opened by the composition root and its end is noted" $ do
      let (asking, actions) = submit idle "/shell"
          (returned, _) = apply asking [App.ShellClosed (Right 0)]
          (broken, _) = apply asking [App.ShellClosed (Left (Error.InvalidInput "no shell"))]
      assertEqual "action" [App.OpenShell] actions
      assertEqual "not busy" False (App.busy asking)
      assertBool "back" (isNotice (newest returned))
      assertBool "failed" (isFailure (newest broken))
  , testCase "a command the agent runs is kept in the pane with its output" $ do
      let (sent, _) = submit idle "run the tests"
          (started, _) = apply sent [bash "t1" ToolActivity.Running (Just "cabal test") Nothing]
          (ended, _) =
            apply started [bash "t1" ToolActivity.Completed Nothing (Just "1 test\nAll passed")]
          runs = maybe [] (.runs) ended.pane
      assertEqual "running" (Just Pane.Running) (statusOf started)
      assertEqual "opened" (Just Pane.Shown) ((.visibility) <$> started.pane)
      assertEqual "one run" 1 (length runs)
      assertEqual "origin" [Pane.Agent "t1"] (map (.origin) runs)
      assertEqual "command" (Just "cabal test") (commandOf ended)
      assertEqual "status" (Just Pane.Done) (statusOf ended)
      assertEqual "rows" [["All passed", "1 test"]] (map Pane.printed runs)
      assertEqual "nothing handed over" Nothing ended.inspection.briefing
  , testCase "the agent's failed command and commands run side by side keep their own output" $ do
      let (sent, _) = submit idle "look around"
          (ended, _) =
            apply
              sent
              [ bash "a" ToolActivity.Running (Just "ls") Nothing
              , bash "b" ToolActivity.Running (Just "false") Nothing
              , bash "a" ToolActivity.Completed Nothing (Just "README.md")
              , bash "b" ToolActivity.Failed Nothing (Just "exit code 1")
              ]
          runs = maybe [] (.runs) ended.pane
      assertEqual
        "runs"
        [("false", Pane.Failed, ["exit code 1"]), ("ls", Pane.Done, ["README.md"])]
        [(run.command, run.status, Pane.printed run) | run <- runs]
  , testCase
      "the pane opens for the agent's command, and tools that are not commands stay out of it"
      $ do
        let (sent, _) = submit idle "go"
            (read_, _) = apply sent [tool ToolActivity.Completed]
            (first, _) = apply sent [bash "a" ToolActivity.Running (Just "ls") Nothing]
            hints model =
              length [() | Transcript.Notice text <- App.entries model, "/pane" `Text.isInfixOf` text]
        assertEqual "no pane" Nothing read_.pane
        assertEqual "opened" (Just Pane.Shown) ((.visibility) <$> first.pane)
        assertEqual "nothing to point out" 0 (hints first)
  , testCase
      "a pane closed by hand opens again for the next command unless that is turned off"
      $ do
        let (sent, _) = submit idle "go"
            (first, _) = apply sent [bash "a" ToolActivity.Running (Just "ls") Nothing, App.Finished]
            (closed, _) = submit first "/pane"
            (again, _) = apply closed [bash "b" ToolActivity.Running (Just "pwd") Nothing]
            (off, _) = submit first "/pane off"
            (quiet, _) = apply off [bash "b" ToolActivity.Running (Just "pwd") Nothing, App.Finished]
            (asked, _) = submit quiet "!make"
            (auto, _) = submit off "/pane auto"
            (reopened, _) = apply auto [bash "c" ToolActivity.Running (Just "id") Nothing]
        assertEqual "closed" (Just Pane.Hidden) ((.visibility) <$> closed.pane)
        assertEqual "opened again" (Just Pane.Shown) ((.visibility) <$> again.pane)
        assertEqual "turned off closes it" (Just Pane.Hidden) ((.visibility) <$> off.pane)
        assertEqual "stays closed" (Just Pane.Hidden) ((.visibility) <$> quiet.pane)
        assertEqual "still recorded" (Just 2) (length . (.runs) <$> quiet.pane)
        assertEqual "my own command opens it" (Just Pane.Shown) ((.visibility) <$> asked.pane)
        assertEqual "auto again" (Just Pane.Shown) ((.visibility) <$> reopened.pane)
  , testCase "with the pane turned off the agent's first command points it out once" $ do
      let (off, _) = submit idle "/pane off"
          (sent, _) = submit off "go"
          (first, _) = apply sent [bash "a" ToolActivity.Running (Just "ls") Nothing]
          (second, _) = apply first [bash "b" ToolActivity.Running (Just "pwd") Nothing]
          hints model =
            length
              [() | Transcript.Notice text <- App.entries model, "/pane shows it" `Text.isInfixOf` text]
      assertEqual "hidden" (Just Pane.Hidden) ((.visibility) <$> first.pane)
      assertEqual "hinted" 1 (hints first)
      assertEqual "hinted once" 1 (hints second)
  , testCase "the user's and the agent's commands share the pane" $ do
      let (running, _) = submit idle "!make"
          (done, _) = apply running [App.ShellFinished (Right 0), App.Finished]
          (sent, _) = submit done "now you"
          (ended, _) =
            apply
              sent
              [ bash "a" ToolActivity.Running (Just "ls") Nothing
              , bash "a" ToolActivity.Completed Nothing (Just "x")
              ]
      assertEqual "shown" (Just Pane.Shown) ((.visibility) <$> ended.pane)
      assertEqual
        "origins"
        (Just [Pane.Agent "a", Pane.User])
        (map (.origin) . (.runs) <$> ended.pane)
  , testCase
      "an agent's command that streams its output shows it as it comes, then its exit status"
      $ do
        let (sent, _) = submit idle "build"
            (streaming, _) =
              apply
                sent
                [ ran "c" ToolActivity.Running (Just "make") Nothing Nothing
                , ran "c" ToolActivity.Running Nothing (Just (ToolActivity.Piece "one\ntw")) Nothing
                , ran "c" ToolActivity.Running Nothing (Just (ToolActivity.Piece "o\n")) Nothing
                ]
            (ended, _) =
              apply
                streaming
                [ ran
                    "c"
                    ToolActivity.Completed
                    Nothing
                    (Just (ToolActivity.Whole "one\ntwo\nthree\n"))
                    (Just 2)
                ]
            (quiet, _) = apply streaming [ran "c" ToolActivity.Completed Nothing Nothing (Just 0)]
            rowsOf model = Pane.printed <$> (model.pane >>= Pane.current)
            tools model = length [() | Transcript.Tool {} <- App.entries model]
        assertEqual "streamed" (Just ["two", "one"]) (rowsOf streaming)
        assertEqual "still running" (Just Pane.Running) (statusOf streaming)
        assertEqual "one tool line" 1 (tools streaming)
        assertEqual "whole" (Just ["three", "two", "one"]) (rowsOf ended)
        assertEqual "exit" (Just (Pane.Exited 2)) (statusOf ended)
        assertEqual "kept" (Just ["two", "one"]) (rowsOf quiet)
        assertEqual "passed" (Just (Pane.Exited 0)) (statusOf quiet)
  , testCase "the Antigravity mode is kept for the next turn and refused for other providers" $ do
      let (switched, _) = apply idle (typed "/provider antigravity" <> [enter, App.Finished])
          (chosen, actions) = submit switched "/mode auto"
          (_, sent) = submit chosen "go"
          (refused, _) = submit idle "/mode auto"
      assertEqual "no action" [] actions
      assertBool "noted" (isNotice (newest chosen))
      assertEqual
        "sent with the mode"
        [AntigravityMode.Auto]
        [ (Conversation.options conversation).antigravityMode
        | App.SendTurn conversation _ _ _ <- sent
        ]
      assertBool "other provider" (isFailure (newest refused))
  , testCase "the wheel scrolls what is under the pointer" $ do
      let wide = fst (App.update idle (App.Resized 120 30))
          (helped, _) = apply wide (concat (replicate 3 (typed "/help" <> [enter])))
          (running, _) = submit helped "!seq 200"
          (printed, _) =
            apply
              running
              ( map (App.ShellOutput . Text.pack . show) [1 .. 200 :: Int]
                  <> [App.ShellFinished (Right 0), App.Finished]
              )
          offsetOf model = (.offset) <$> model.pane
          (overPane, _) = apply printed [App.Wheel 3 (100, 10)]
          (overText, _) = apply printed [App.Wheel 3 (10, 10)]
          (overInput, _) = apply printed [App.Wheel 3 (100, 29)]
          (hidden, _) = submit printed "/pane"
          (noPane, _) = apply hidden [App.Wheel 3 (100, 10)]
      assertEqual "pane moved" (Just 3) (offsetOf overPane)
      assertEqual "transcript kept" 0 overPane.scroll
      assertEqual "transcript moved" 3 overText.scroll
      assertEqual "pane kept" (Just 0) (offsetOf overText)
      assertEqual "the input line is not the pane" (Just 0) (offsetOf overInput)
      assertEqual "a hidden pane is not scrolled" (Just 0) (offsetOf noPane)
      assertEqual "the transcript takes it" 3 noPane.scroll
  , testCase "a pane below the transcript takes the wheel only on its own rows" $ do
      let (running, _) = submit idle "!seq 200"
          (printed, _) =
            apply
              running
              ( map (App.ShellOutput . Text.pack . show) [1 .. 200 :: Int]
                  <> [App.ShellFinished (Right 0), App.Finished]
              )
          offsetOf model = (.offset) <$> model.pane
          (above, _) = apply printed [App.Wheel 3 (10, 5)]
          (below, _) = apply printed [App.Wheel 3 (10, 18)]
      assertEqual "above" (Just 0) (offsetOf above)
      assertEqual "below" (Just 3) (offsetOf below)
  , testCase "the pane has keys that a terminal multiplexer leaves alone" $ do
      let (running, _) = submit idle "!seq 200"
          (printed, _) =
            apply
              running
              ( map (App.ShellOutput . Text.pack . show) [1 .. 200 :: Int]
                  <> [App.ShellFinished (Right 0), App.Finished]
              )
          offsetOf model = (.offset) <$> model.pane
          pressed pressedKey modifiers = fst (apply printed [App.Key pressedKey modifiers])
          (hidden, _) = submit printed "/pane"
          (plainPage, _) = apply hidden [App.Key KPageUp [MShift]]
      assertBool "shift page up" (maybe False (> 0) (offsetOf (pressed KPageUp [MShift])))
      assertBool "alt page up" (maybe False (> 0) (offsetOf (pressed KPageUp [MMeta])))
      assertEqual "alt up" (Just 1) (offsetOf (pressed KUp [MMeta]))
      assertEqual "plain page up is the transcript's" (Just 0) (offsetOf (pressed KPageUp []))
      assertEqual "without a pane it is the transcript's too" (Just 0) (offsetOf plainPage)
  , testCase "home and end jump when nothing is being typed" $ do
      let (helped, _) = apply idle (concat (replicate 3 (typed "/help" <> [enter])))
          (running, _) = submit helped "!seq 200"
          (printed, _) =
            apply
              running
              ( map (App.ShellOutput . Text.pack . show) [1 .. 200 :: Int]
                  <> [App.ShellFinished (Right 0), App.Finished]
              )
          (up, _) = apply printed [App.Key KHome [], App.Key KPageUp [MMeta]]
          (down, _) = apply up [App.Key KEnd []]
          (typing, _) = apply up (typed "ab" <> [App.Key KHome [], App.Key KEnd []])
      assertBool "top" (up.scroll > 0)
      assertBool "pane up" (maybe False ((> 0) . (.offset)) up.pane)
      assertEqual "newest" 0 down.scroll
      assertEqual "pane newest" (Just 0) ((.offset) <$> down.pane)
      assertEqual "typing keeps the view" up.scroll typing.scroll
      assertEqual "and edits the line" "ab" (Editor.contents typing.composer.editor)
  , testCase "C-x o moves between the input, the conversation and the pane" $ do
      let (reading, _) = apply scrollable otherWindow
          (onPane, _) = apply reading otherWindow
          (around, _) = apply onPane otherWindow
          (bare, _) = apply idle (otherWindow <> otherWindow)
          (pending, _) = apply scrollable [ctrl 'x']
          (closed, _) = apply onPane [ctrl 'x', App.Key (KChar '1') []]
          (_, leaving) = apply scrollable [ctrl 'x', ctrl 'c']
          (dropped, _) = apply scrollable [ctrl 'x', ctrl 'g', App.Key (KChar 'o') []]
      assertEqual "prefix pending" App.ControlX pending.chord
      assertEqual "conversation" App.OnConversation (App.area reading)
      assertEqual "prefix cleared" App.NoChord reading.chord
      assertEqual "pane" App.OnPane (App.area onPane)
      assertEqual "back to the input" App.OnInput (App.area around)
      assertEqual "two areas without a pane" App.OnInput (App.area bare)
      assertEqual "pane closed" (Just Pane.Hidden) ((.visibility) <$> closed.pane)
      assertEqual "focus returns" App.OnInput (App.area closed)
      assertEqual "C-x C-c quits" [App.Quit] leaving
      assertEqual "C-g drops the prefix" "o" (Editor.contents dropped.composer.editor)
  , testCase "Emacs keys scroll the focused area" $ do
      let offsetOf model = (.offset) <$> model.pane
          (pageUp, _) = apply scrollable [meta 'v']
          (pageDown, _) = apply pageUp [ctrl 'v']
          (first, _) = apply scrollable [meta '<']
          (latest, _) = apply first [meta '>']
          (escaped, _) = apply scrollable [App.Key KEsc [], App.Key (KChar 'v') []]
          (reading, _) = apply scrollable otherWindow
          (line, _) = apply reading [ctrl 'p']
          (lineBack, _) = apply line [ctrl 'n']
          (onPane, _) = apply reading otherWindow
          (paneUp, _) = apply onPane [meta 'v']
          (paneDown, _) = apply paneUp [ctrl 'v']
          (paneLine, _) = apply onPane [ctrl 'p']
          (paneTop, _) = apply onPane [meta '<']
          (paneEnd, _) = apply paneTop [meta '>']
          (recentred, _) = apply paneTop [ctrl 'l']
          (otherDown, _) = apply paneUp [ctrl 'x', App.Key (KChar 'o') [], App.Key (KChar 'v') [MCtrl, MMeta]]
      assertBool "M-v pages up" (pageUp.scroll > 0)
      assertEqual "C-v pages down" 0 pageDown.scroll
      assertBool "M-< reaches the oldest" (first.scroll > pageUp.scroll)
      assertEqual "M-> returns" 0 latest.scroll
      assertEqual "ESC v is M-v" pageUp.scroll escaped.scroll
      assertEqual "escape consumed" App.NoChord escaped.chord
      assertEqual "C-p scrolls a line when reading" 1 line.scroll
      assertEqual "C-n scrolls back" 0 lineBack.scroll
      assertBool "M-v on the pane" (maybe False (> 0) (offsetOf paneUp))
      assertEqual "the conversation stays" 0 paneUp.scroll
      assertEqual "C-v on the pane" (Just 0) (offsetOf paneDown)
      assertEqual "C-p on the pane" (Just 1) (offsetOf paneLine)
      assertBool "M-< on the pane" (offsetOf paneTop > offsetOf paneUp)
      assertBool
        "the oldest page stays filled"
        (maybe False (\pane -> pane.offset < Pane.extent pane) paneTop.pane)
      assertEqual "M-> on the pane" (Just 0) (offsetOf paneEnd)
      assertEqual "C-l shows the newest" (Just 0) (offsetOf recentred)
      assertEqual "C-M-v scrolls the other window" (Just 0) (offsetOf otherDown)
  , testCase "reading ends when the user types, enters or presses C-g" $ do
      let (reading, _) = apply scrollable otherWindow
          (writing, _) = apply reading (typed "a")
          (entered, sent) = apply reading [enter]
          (stopped, _) = apply reading [ctrl 'g']
          (recalled, _) = apply scrollable [ctrl 'p']
      assertEqual "typing returns" App.OnInput (App.area writing)
      assertEqual "and writes" "a" (Editor.contents writing.composer.editor)
      assertEqual "enter returns" App.OnInput (App.area entered)
      assertEqual "without sending" [] sent
      assertEqual "C-g returns" App.OnInput (App.area stopped)
      assertBool "C-p recalls input when typing" (not (Editor.isEmpty recalled.composer.editor))
      assertEqual "and leaves the view" 0 recalled.scroll
  , testCase "the input line edits by word and yanks what was killed" $ do
      let (written, _) = apply idle (typed "alpha beta gamma")
          (back, _) = apply written [meta 'b', meta 'b']
          (cut, _) = apply back [meta 'd']
          (yanked, _) = apply cut [ctrl 'e', ctrl 'y']
          (rubbed, _) = apply written [App.Key (KChar '\DEL') [MMeta]]
          (forward, _) = apply written ([ctrl 'a', meta 'f'] <> typed "!")
          (swapped, _) = apply idle (typed "ab" <> [ctrl 't'])
          (moved, _) = apply idle (typed "abc" <> [ctrl 'b', ctrl 'b', ctrl 'f'] <> typed "X")
      assertEqual "M-d" "alpha  gamma" (Editor.contents cut.composer.editor)
      assertEqual "kept" "beta" cut.composer.killed
      assertEqual "C-y" "alpha  gammabeta" (Editor.contents yanked.composer.editor)
      assertEqual "M-DEL" "alpha beta " (Editor.contents rubbed.composer.editor)
      assertEqual "M-f" "alpha! beta gamma" (Editor.contents forward.composer.editor)
      assertEqual "C-t" "ba" (Editor.contents swapped.composer.editor)
      assertEqual "C-b and C-f" "abXc" (Editor.contents moved.composer.editor)
  ]
