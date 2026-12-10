module Presentation.Command
  ( Command (..)
  , Entry (..)
  , Section (..)
  , parse
  , sections
  , help
  ) where

import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider

data Command
  = Send Text
  | Login {deviceCode :: Bool}
  | Logout
  | Status
  | Models
  | SwitchProvider Provider
  | NewSession
  | Clear
  | ListSessions
  | ShowHistory (Maybe Text)
  | Resume Text
  | SetModel (Maybe Text)
  | SetFormat ReplyFormat
  | ToggleRaw
  | ToggleTools
  | SetPermissionMode ClaudePermissionMode
  | SetApproval CodexPolicy.Approval
  | SetSandbox CodexPolicy.Sandbox
  | ShowHelp
  | Quit
  | Skip
  | Invalid Text
  deriving stock (Eq, Show)

data Entry = Entry
  { syntax :: Text
  , summary :: Text
  }
  deriving stock (Eq, Show)

data Section = Section
  { title :: Text
  , entries :: [Entry]
  }
  deriving stock (Eq, Show)

choices :: (a -> Text) -> [a] -> Text
choices toText values = Text.intercalate ", " (map toText values)

alternatives :: (a -> Text) -> [a] -> Text
alternatives toText values = Text.intercalate "|" (map toText values)

login :: Entry
login = Entry {syntax = "/login", summary = "sign in with a browser"}

loginDevice :: Entry
loginDevice = Entry {syntax = "/login device", summary = "sign in with a device code (Codex)"}

logout :: Entry
logout = Entry {syntax = "/logout", summary = "sign out"}

status :: Entry
status = Entry {syntax = "/status", summary = "show the sign-in status"}

provider :: Entry
provider =
  Entry
    { syntax = "/provider " <> alternatives Provider.name Provider.all
    , summary = "switch provider (starts a new session)"
    }

newSession :: Entry
newSession = Entry {syntax = "/new", summary = "start a new session and clear the screen"}

clear :: Entry
clear = Entry {syntax = "/clear", summary = "clear the screen while keeping the session"}

sessions :: Entry
sessions = Entry {syntax = "/sessions", summary = "list recent sessions for the current provider"}

history :: Entry
history =
  Entry
    { syntax = "/history [query]"
    , summary = "list earlier prompts (Enter in transcript to recall)"
    }

resume :: Entry
resume = Entry {syntax = "/resume ID", summary = "continue an earlier session"}

format :: Entry
format =
  Entry
    { syntax = "/format " <> alternatives ReplyFormat.toText ReplyFormat.all
    , summary = "reply syntax and its rendering (starts a new session)"
    }

raw :: Entry
raw = Entry {syntax = "/raw", summary = "toggle rendered and raw reply view"}

tools :: Entry
tools = Entry {syntax = "/tools", summary = "show or hide the right-side tool activity pane"}

models :: Entry
models = Entry {syntax = "/models", summary = "list available models"}

model :: Entry
model = Entry {syntax = "/model [ID]", summary = "use model ID (no ID: default model)"}

permissionMode :: Entry
permissionMode =
  Entry
    { syntax =
        "/permission " <> alternatives ClaudePermissionMode.toText ClaudePermissionMode.all
    , summary = "Claude only: how tool use is approved"
    }

approval :: Entry
approval =
  Entry
    { syntax = "/approval " <> alternatives CodexPolicy.approvalToText CodexPolicy.approvals
    , summary = "Codex only: when to ask before running commands"
    }

sandbox :: Entry
sandbox =
  Entry
    { syntax = "/sandbox " <> alternatives CodexPolicy.sandboxToText CodexPolicy.sandboxes
    , summary = "Codex only: what commands may touch"
    }

showHelp :: Entry
showHelp = Entry {syntax = "/help", summary = "show this help"}

quit :: Entry
quit = Entry {syntax = "/quit", summary = "leave (also /exit)"}

sections :: [Section]
sections =
  [ Section {title = "Account", entries = [login, loginDevice, logout, status]}
  , Section
      { title = "Provider and session"
      , entries = [provider, newSession, clear, sessions, history, resume, format, raw, tools]
      }
  , Section {title = "Model", entries = [models, model]}
  , Section {title = "Permissions", entries = [permissionMode, approval, sandbox]}
  , Section {title = "General", entries = [showHelp, quit]}
  ]

pick
  :: Text -> (Text -> Maybe a) -> (a -> Text) -> [a] -> (a -> Command) -> Text -> Command
pick name ofText toText values make value = case ofText value of
  Just parsed -> make parsed
  Nothing ->
    Invalid ("Unknown " <> name <> " " <> value <> "; use one of: " <> choices toText values)

usage :: Entry -> Command
usage entry = Invalid ("Usage: " <> entry.syntax)

parseCommand :: [Text] -> Command
parseCommand = \case
  ["/exit"] -> Quit
  ["/quit"] -> Quit
  ["/help"] -> ShowHelp
  ["/login"] -> Login {deviceCode = False}
  ["/login", "device"] -> Login {deviceCode = True}
  "/login" : _ -> Invalid "Usage: /login [device]"
  ["/logout"] -> Logout
  ["/status"] -> Status
  ["/models"] -> Models
  ["/new"] -> NewSession
  "/new" : _ -> usage newSession
  ["/clear"] -> Clear
  "/clear" : _ -> usage clear
  ["/sessions"] -> ListSessions
  "/sessions" : _ -> usage sessions
  ["/history"] -> ShowHistory Nothing
  "/history" : terms -> ShowHistory (Just (Text.unwords terms))
  ["/resume", session] -> Resume session
  "/resume" : _ -> usage resume
  ["/model"] -> SetModel Nothing
  ["/model", chosen] -> SetModel (Just chosen)
  "/model" : _ -> usage model
  ["/format", name] ->
    pick "format" ReplyFormat.ofText ReplyFormat.toText ReplyFormat.all SetFormat name
  "/format" : _ -> usage format
  ["/raw"] -> ToggleRaw
  "/raw" : _ -> usage raw
  ["/tools"] -> ToggleTools
  "/tools" : _ -> usage tools
  ["/provider", name] ->
    pick "provider" Provider.ofText Provider.name Provider.all SwitchProvider name
  "/provider" : _ -> usage provider
  ["/permission", mode] ->
    pick
      "permission mode"
      ClaudePermissionMode.ofText
      ClaudePermissionMode.toText
      ClaudePermissionMode.all
      SetPermissionMode
      mode
  "/permission" : _ -> usage permissionMode
  ["/approval", policy] ->
    pick
      "approval policy"
      CodexPolicy.approvalOfText
      CodexPolicy.approvalToText
      CodexPolicy.approvals
      SetApproval
      policy
  "/approval" : _ -> usage approval
  ["/sandbox", mode] ->
    pick
      "sandbox"
      CodexPolicy.sandboxOfText
      CodexPolicy.sandboxToText
      CodexPolicy.sandboxes
      SetSandbox
      mode
  "/sandbox" : _ -> usage sandbox
  name : _ -> Invalid ("Unknown command " <> name <> "; type /help for commands.")
  [] -> Skip

parse :: Text -> Command
parse line
  | Text.null text = Skip
  | "/" `Text.isPrefixOf` text =
      parseCommand (filter (not . Text.null) (Text.splitOn " " text))
  | otherwise = Send text
  where
    text = Text.strip line

entryLines :: Entry -> [Text]
entryLines entry = ["  " <> entry.syntax, "      " <> entry.summary]

sectionLines :: Section -> [Text]
sectionLines section = (section.title <> ":") : concatMap entryLines section.entries

help :: [Text]
help =
  ["Type a message and press Enter to send it to the agent."]
    <> concatMap sectionLines sections
    <> [ "Keys (Emacs-style):"
       , "  C-x o / S-Tab     switch focus across input, transcript, and tools (or click)"
       , "  Tab               enter transcript (from input); fold/expand block or tool"
       , "  C-x t / C-x 1     toggle or close the right-side tool activity pane"
       , "  C-x C-c           quit"
       , "  C-g               cancel prefix/search/mark / return to input / clear input"
       , "  C-c               cancel the running operation (quit when idle)"
       , "  M-v / C-v         scroll pane up / down a page (also PgUp/PgDn, wheel)"
       , "  M-< / M->         jump to top / bottom of active pane"
       , "  C-p / C-n         move line cursor in transcript/tools; recall history in input"
       , "  C-SPC / M-w / c   set region mark, copy region/line/URL, or copy code block"
       , "  Enter             copy URL / recall history / resume session in transcript"
       , "  C-r / M-p / M-n   reverse search or recall earlier input (in input focus)"
       , "  C-a/e C-b/f M-b/f move start/end, char, or word in input"
       , "  C-k/u/w M-d C-y   kill to end/start/word, forward word, and yank"
       , "  C-t / C-h / C-d   transpose chars, backspace, delete char (or quit if empty)"
       ]
