module Protocol.ClaudeTurn
  ( State (..)
  , Input (..)
  , Command (..)
  , Need (..)
  , maxHeld
  , start
  , step
  , need
  ) where

import Chat.Completion (Completion)
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Chat.Turn (Turn)
import Chat.Turn qualified as Turn
import Data.Aeson (Value)
import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Protocol.ClaudeProtocol qualified as Claude

data State
  = Initializing {text :: Text, held :: [Claude.Message]}
  | Conversing Turn
  | Deciding
      { requestId :: Value
      , input :: Value
      , interaction :: Interaction.Request
      , resume :: State
      }
  | Closing Completion
  | Halted (Either Error Completion)
  deriving stock (Eq, Show)

data Input
  = Received Value
  | Decided Interaction.Response
  | Exited (Either Error ())
  deriving stock (Eq, Show)

data Command
  = Send Value
  | Emit Event
  | CloseInput
  deriving stock (Eq, Show)

data Need
  = Message
  | Decision Interaction.Request
  | Exit
  | Halt (Either Error Completion)
  deriving stock (Eq, Show)

maxHeld :: Int
maxHeld = 1024

halt :: Error -> (State, [Command])
halt failure = (Halted (Left failure), [])

start :: Prompt -> (State, [Command])
start prompt =
  (Initializing {text = prompt.text, held = []}, [Send Claude.initializeRequest])

signalsOf :: Claude.Message -> [Turn.Signal]
signalsOf = \case
  Claude.SessionStarted session -> [Turn.SessionOpened session]
  Claude.TextDelta delta -> [Turn.TextStreamed delta]
  Claude.ToolActivities tools -> map Turn.ToolReported tools
  Claude.Completed {sessionId, result} -> [Turn.Finished {sessionId, summary = result}]
  Claude.Failed reason -> [Turn.Broke (Error.TurnFailed reason)]
  Claude.Initialized -> []
  Claude.Ignored -> []
  Claude.PermissionRequest {} -> []
  Claude.UnsupportedControlRequest _ -> []

settle :: Turn -> [Event] -> (State, [Command])
settle turn events = case turn of
  Turn.Completed completion -> (Closing completion, commands <> [CloseInput])
  Turn.Failed failure -> (Halted (Left failure), commands)
  Turn.Streaming {} -> (Conversing turn, commands)
  where
    commands = map Emit events

control :: State -> Claude.Message -> Maybe (State, [Command])
control state = \case
  Claude.PermissionRequest {requestId, input, interaction} ->
    Just (Deciding {requestId, input, interaction, resume = state}, [])
  Claude.UnsupportedControlRequest requestId ->
    Just (state, [Send (Claude.unsupportedControlResponse requestId)])
  _ -> Nothing

converse :: Turn -> Claude.Message -> (State, [Command])
converse turn message = case control (Conversing turn) message of
  Just transition -> transition
  Nothing -> uncurry settle (Turn.run turn (signalsOf message))

replay :: [Claude.Message] -> (State, [Command])
replay held = foldl' advance (Conversing Turn.start, []) (reverse held)
  where
    advance (state, commands) message = case state of
      Conversing turn ->
        let (next, more) = converse turn message
         in (next, commands <> more)
      _ -> (state, commands)

initialize :: Text -> [Claude.Message] -> Claude.Message -> (State, [Command])
initialize text held = \case
  Claude.Initialized ->
    let (state, commands) = replay held
     in (state, Send (Claude.userMessage text) : commands)
  message -> case control Initializing {text, held} message of
    Just transition -> transition
    Nothing
      | length held >= maxHeld ->
          halt (Error.ProtocolViolation "Too many initialization events")
      | otherwise -> (Initializing {text, held = message : held}, [])

receive :: State -> Value -> (State, [Command])
receive state json = case Claude.decode json of
  Left failure -> halt failure
  Right message -> case state of
    Initializing {text, held} -> initialize text held message
    Conversing turn -> converse turn message
    Deciding {} -> (state, [])
    Closing _ -> (state, [])
    Halted _ -> (state, [])

step :: State -> Input -> (State, [Command])
step state event = case (state, event) of
  (Initializing {}, Received json) -> receive state json
  (Conversing _, Received json) -> receive state json
  (Deciding {requestId, input, interaction, resume}, Decided response) ->
    (resume, [Send (Claude.permissionResponse requestId input interaction response)])
  (Closing completion, Exited (Right ())) -> (Halted (Right completion), [])
  (Closing _, Exited (Left failure)) -> halt failure
  _ -> (state, [])

need :: State -> Need
need = \case
  Initializing {} -> Message
  Conversing _ -> Message
  Deciding {interaction} -> Decision interaction
  Closing _ -> Exit
  Halted outcome -> Halt outcome
