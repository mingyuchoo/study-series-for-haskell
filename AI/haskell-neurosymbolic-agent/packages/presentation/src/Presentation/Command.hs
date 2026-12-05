module Presentation.Command
  ( Command (..)
  , Checking (..)
  , Entry (..)
  , Section (..)
  , parse
  , sections
  , help
  ) where

import Chat.AntigravityMode (AntigravityMode)
import Chat.AntigravityMode qualified as AntigravityMode
import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Presentation.Pane qualified as Pane

data Checking = NoChecking | CheckStated | CheckAsked
  deriving stock (Eq, Show)

data Command
  = Send Text
  | Login {deviceCode :: Bool}
  | Logout
  | Status
  | Models
  | SwitchProvider Provider
  | NewSession
  | ChangeDirectory (Maybe Text)
  | Shell Text
  | OpenShell
  | TogglePane
  | SetPaneOpening Pane.Opening
  | Resume Text
  | SetModel (Maybe Text)
  | SetFormat ReplyFormat
  | SetPermissionMode ClaudePermissionMode
  | SetMode AntigravityMode
  | SetApproval CodexPolicy.Approval
  | SetSandbox CodexPolicy.Sandbox
  | Prove Text
  | SetChecking Checking
  | SetCheck (Maybe Text)
  | RunCheck
  | SetRepair (Maybe Text)
  | ShowRepair
  | SetRunner (Maybe Text)
  | Probe Text
  | ShowProof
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
newSession = Entry {syntax = "/new", summary = "start a new session"}

directory :: Entry
directory =
  Entry
    { syntax = "/cd [DIRECTORY]"
    , summary =
        "work in DIRECTORY (starts a new session); no DIRECTORY: show the working directory"
    }

resume :: Entry
resume = Entry {syntax = "/resume ID", summary = "continue an earlier session"}

format :: Entry
format =
  Entry
    { syntax = "/format " <> alternatives ReplyFormat.toText ReplyFormat.all
    , summary = "reply syntax and its highlighting (starts a new session)"
    }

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

agentMode :: Entry
agentMode =
  Entry
    { syntax = "/mode " <> alternatives AntigravityMode.toText AntigravityMode.all
    , summary = "Antigravity only: what is approved without asking"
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

prove :: Entry
prove =
  Entry
    { syntax = "/prove CLAIM"
    , summary = "state CLAIM in Lean, confirm the statement, then check a proof with Lean"
    }

checking :: Entry
checking =
  Entry
    { syntax = "/verify ask|on|off"
    , summary =
        "check the Lean claims in answers (on by default); ask also asks for them when an answer has none"
    }

projectCheck :: Entry
projectCheck =
  Entry
    { syntax = "/check [COMMAND|off]"
    , summary =
        "run COMMAND (for example cabal test) after a turn in which the agent may have changed files; no COMMAND: run it now"
    }

repair :: Entry
repair =
  Entry
    { syntax = "/repair [N|off]"
    , summary =
        "when the project check fails, ask the agent to fix it and check again, at most N times (off by default)"
    }

runner :: Entry
runner =
  Entry
    { syntax = "/runner [EXT COMMAND|off]"
    , summary =
        "how /property runs a test: file extension, then the command (for example /runner py python3)"
    }

property :: Entry
property =
  Entry
    { syntax = "/property CLAIM"
    , summary =
        "have the agent write a test that searches the real code for a counterexample to CLAIM, confirm it, then run it"
    }

shell :: Entry
shell =
  Entry
    { syntax = "!COMMAND"
    , summary =
        "run COMMAND with sh in the working directory and show its output in a pane; it runs as you, without a sandbox"
    }

openShell :: Entry
openShell =
  Entry
    { syntax = "/shell"
    , summary =
        "leave the interface for your shell in the working directory; exit it to come back"
    }

pane :: Entry
pane =
  Entry
    { syntax = "/pane [auto|off]"
    , summary =
        "hide or show the command pane; auto opens it when a command runs, off keeps it closed"
    }

showProof :: Entry
showProof = Entry {syntax = "/proof", summary = "show the last verified statement and proof"}

showHelp :: Entry
showHelp = Entry {syntax = "/help", summary = "show this help"}

quit :: Entry
quit = Entry {syntax = "/quit", summary = "leave (also /exit)"}

sections :: [Section]
sections =
  [ Section {title = "Account", entries = [login, loginDevice, logout, status]}
  , Section
      { title = "Provider and session"
      , entries = [provider, newSession, resume, format, directory]
      }
  , Section {title = "Model", entries = [models, model]}
  , Section {title = "Permissions", entries = [permissionMode, approval, sandbox, agentMode]}
  , Section
      { title = "Verification"
      , entries = [prove, showProof, checking, projectCheck, repair, runner, property]
      }
  , Section {title = "Terminal", entries = [shell, openShell, pane]}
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
  ["/shell"] -> OpenShell
  "/shell" : _ -> usage openShell
  ["/pane"] -> TogglePane
  ["/pane", "auto"] -> SetPaneOpening Pane.Automatic
  ["/pane", "off"] -> SetPaneOpening Pane.Manual
  "/pane" : _ -> usage pane
  ["/cd"] -> ChangeDirectory Nothing
  "/cd" : path -> ChangeDirectory (Just (Text.unwords path))
  ["/resume", session] -> Resume session
  "/resume" : _ -> usage resume
  ["/model"] -> SetModel Nothing
  ["/model", chosen] -> SetModel (Just chosen)
  "/model" : _ -> usage model
  ["/format", name] ->
    pick "format" ReplyFormat.ofText ReplyFormat.toText ReplyFormat.all SetFormat name
  "/format" : _ -> usage format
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
  ["/mode", name] ->
    pick "mode" AntigravityMode.ofText AntigravityMode.toText AntigravityMode.all SetMode name
  "/mode" : _ -> usage agentMode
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
  ["/prove"] -> usage prove
  "/prove" : claim -> Prove (Text.unwords claim)
  ["/proof"] -> ShowProof
  ["/verify", "ask"] -> SetChecking CheckAsked
  ["/verify", "on"] -> SetChecking CheckStated
  ["/verify", "off"] -> SetChecking NoChecking
  "/verify" : _ -> usage checking
  ["/runner", "off"] -> SetRunner Nothing
  "/runner" : chosen@(_ : _ : _) -> SetRunner (Just (Text.unwords chosen))
  "/runner" : _ -> usage runner
  ["/property"] -> usage property
  "/property" : claim -> Probe (Text.unwords claim)
  ["/check"] -> RunCheck
  ["/check", "off"] -> SetCheck Nothing
  "/check" : command -> SetCheck (Just (Text.unwords command))
  ["/repair"] -> ShowRepair
  ["/repair", "off"] -> SetRepair Nothing
  ["/repair", count] -> SetRepair (Just count)
  "/repair" : _ -> usage repair
  "/proof" : _ -> usage showProof
  name : _ -> Invalid ("Unknown command " <> name <> "; type /help for commands.")
  [] -> Skip

parse :: Text -> Command
parse line
  | Text.null text = Skip
  | Just command <- Text.stripPrefix "!" text = shellCommand (Text.strip command)
  | "/" `Text.isPrefixOf` text =
      parseCommand (filter (not . Text.null) (Text.splitOn " " text))
  | otherwise = Send text
  where
    text = Text.strip line
    shellCommand trimmed
      | Text.null trimmed = usage shell
      | otherwise = Shell trimmed

entryLines :: Entry -> [Text]
entryLines entry = ["  " <> entry.syntax, "      " <> entry.summary]

sectionLines :: Section -> [Text]
sectionLines section = (section.title <> ":") : concatMap entryLines section.entries

help :: [Text]
help =
  ["Type a message and press Enter to send it to the agent."]
    <> concatMap sectionLines sections
    <> [ "Keys:"
       , "  The keys follow Emacs: C- is Ctrl, M- is Alt (or Esc, then the key)."
       , "  C-x o        move between the input line, the conversation and the command pane"
       , "  C-x 1, C-x 0 close the command pane"
       , "  C-x C-c      quit"
       , "  C-g          answer no / cancel the running operation / return to the input line"
       , "  C-c          the same, then clear the input, then quit"
       , "  C-v, M-v     page down / up in the focused area (the conversation from the input line)"
       , "  M-<, M->     oldest / newest"
       , "  C-n, C-p     one line down / up while reading; earlier input while typing (also Up/Down)"
       , "  C-M-v        page the other area down (Alt-PgUp/PgDn and Alt-Up/Down go both ways)"
       , "  C-l          show the newest of both"
       , "  PgUp/PgDn    page the focused area; Home/End oldest / newest while the input is empty"
       , "  Mouse wheel  scroll what is under the pointer"
       , "  Typing or Enter while reading returns to the input line"
       , "  Input line:  C-a C-e C-b C-f M-b M-f C-d M-d M-DEL C-k C-u C-w C-t C-y"
       , "  Tab          complete the directory after /cd"
       ]
