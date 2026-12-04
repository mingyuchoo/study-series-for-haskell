module Presentation.Execute
  ( execute
  , directoryChanged
  ) where

import Chat.AntigravityMode (AntigravityMode)
import Chat.AntigravityMode qualified as AntigravityMode
import Chat.ClaudePermissionMode (ClaudePermissionMode)
import Chat.ClaudePermissionMode qualified as ClaudePermissionMode
import Chat.CodexPolicy (CodexPolicy)
import Chat.CodexPolicy qualified as CodexPolicy
import Chat.Conversation qualified as Conversation
import Chat.Prompt qualified as Prompt
import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Maybe (isJust)
import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Presentation.Checks qualified as Checks
import Presentation.Command (Command)
import Presentation.Command qualified as Command
import Presentation.Console qualified as Console
import Presentation.Inspection qualified as Inspection
import Presentation.Model
import Presentation.Render qualified as Render
import Presentation.ToolNames qualified as ToolNames
import Presentation.Transcript qualified as Transcript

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

setMode :: Model -> AntigravityMode -> (Model, [Action])
setMode model mode =
  providerOnly
    model
    Provider.Antigravity
    "/mode"
    ( notice
        (withOptions model (options model) {Prompt.antigravityMode = mode})
        ("Mode: " <> AntigravityMode.toText mode)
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
  Command.TogglePane -> False
  Command.SetPaneOpening _ -> False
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
      Command.Prove text -> Checks.prove model text
      Command.ShowProof -> (Checks.showProof model, [])
      Command.SetChecking enabled -> (Checks.setChecking model enabled, [])
      Command.SetCheck chosen -> (Checks.setCheck model chosen, [])
      Command.RunCheck -> Checks.runCheck model
      Command.SetRepair chosen -> (Checks.setRepair model chosen, [])
      Command.ShowRepair -> (notice model (Checks.repairSetting model), [])
      Command.SetRunner chosen -> (Checks.setRunner model chosen, [])
      Command.Probe text -> Checks.probe model text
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
      Command.Shell line -> Console.run model line
      Command.OpenShell -> Console.openShell model
      Command.TogglePane -> (Console.toggle model, [])
      Command.SetPaneOpening chosen -> (Console.setOpening model chosen, [])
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
      Command.SetMode mode -> setMode model mode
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
    ( inspected
        (informed (push (halted model) (Transcript.User text)))
        (Inspection.briefed Nothing . Inspection.rested)
    )
      { reply = Silent
      }
    ("Waiting for " <> Provider.displayName model.provider)
    [SendTurn model.conversation text model.inspection.briefing model.inspection.checking]
  where
    informed shown
      | isJust model.inspection.briefing =
          notice shown "Sent with the result the harness last reported."
      | otherwise = shown

directoryChanged :: Model -> Either Error Text -> Model
directoryChanged model = \case
  Left reason -> reportError model reason
  Right directory
    | directory == model.directory -> notice model ("Already working in " <> directory)
    | otherwise ->
        notice
          ( inspected
              (halted model)
              (Inspection.settled . Inspection.briefed Nothing . Inspection.rested)
          )
            { directory
            , conversation = Conversation.reset model.conversation
            , names = ToolNames.empty
            }
          (workingIn directory <> "; started a new session.")
