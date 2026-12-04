module Protocol.AntigravityTurn
  ( Phase (..)
  , State (..)
  , Input (..)
  , Command (..)
  , Need (..)
  , start
  , step
  , need
  ) where

import Chat.AntigravityMode qualified as AntigravityMode
import Chat.Completion (Completion)
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Chat.Turn (Turn)
import Chat.Turn qualified as Turn
import Data.Aeson (Value)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Protocol.AntigravityProtocol qualified as Acp
import Protocol.CodexProtocol qualified as Codex
import Protocol.CodexRpc (CodexRpc)
import Protocol.CodexRpc qualified as CodexRpc
import Protocol.Machine (Command (..), Input (..), Need (..))

data Phase
  = OpeningSession Int
  | SelectingMode {id :: Int, sessionId :: Text, turn :: Turn}
  | SelectingModel {id :: Int, sessionId :: Text, turn :: Turn}
  | Prompting {id :: Int, sessionId :: Text, turn :: Turn}
  | Deciding
      { requestId :: Value
      , call :: Acp.Call
      , interaction :: Interaction.Request
      , resume :: Phase
      }
  | Halted (Either Error Completion)
  deriving stock (Eq, Show)

data State = State
  { phase :: Phase
  , rpc :: CodexRpc
  , cwd :: Text
  , prompt :: Prompt
  }
  deriving stock (Eq, Show)

halt :: State -> Error -> (State, [Command])
halt state failure = (state {phase = Halted (Left failure)}, [])

violation :: State -> Text -> (State, [Command])
violation state reason = halt state (Error.ProtocolViolation reason)

send :: Value -> Command
send = Send . Acp.envelope

invoke :: State -> Acp.Call -> (Int -> Phase) -> (State, [Command])
invoke state call next = (state {rpc, phase = next number}, [send json])
  where
    (rpc, number, json) = CodexRpc.request state.rpc call

start :: CodexRpc -> Text -> Prompt -> (State, [Command])
start rpc cwd prompt =
  invoke
    State {phase = Halted (Left Error.Cancelled), rpc, cwd, prompt}
    (Acp.sessionOpen cwd prompt.sessionId)
    OpeningSession

ask :: State -> Text -> Turn -> (State, [Command])
ask state sessionId turn =
  invoke
    state
    (Acp.prompt sessionId text)
    (\number -> Prompting {id = number, sessionId, turn})
  where
    text = case state.prompt.sessionId of
      Nothing -> Acp.withInstructions (Prompt.instructions state.prompt.options) state.prompt.text
      Just _ -> state.prompt.text

opened :: State -> Text -> (State, [Command])
opened state sessionId = (next, map Emit events <> commands)
  where
    (turn, events) = Turn.step Turn.start (Turn.SessionOpened sessionId)
    mode = state.prompt.options.antigravityMode
    untouched = isNothing state.prompt.sessionId && mode == AntigravityMode.Default
    (next, commands)
      | untouched = chooseModel state sessionId turn
      | otherwise =
          invoke
            state
            (Acp.setMode sessionId mode)
            (\number -> SelectingMode {id = number, sessionId, turn})

chooseModel :: State -> Text -> Turn -> (State, [Command])
chooseModel state sessionId turn = case state.prompt.options.model of
  Just model ->
    invoke
      state
      (Acp.setModel sessionId model)
      (\number -> SelectingModel {id = number, sessionId, turn})
  Nothing -> ask state sessionId turn

settle :: State -> Int -> Text -> Turn -> [Event] -> (State, [Command])
settle state number sessionId turn events = (state {phase}, map Emit events)
  where
    phase = maybe Prompting {id = number, sessionId, turn} Halted (Turn.outcome turn)

signal :: State -> Int -> Text -> Turn -> Turn.Signal -> (State, [Command])
signal state number sessionId turn event =
  uncurry (settle state number sessionId) (Turn.step turn event)

follow :: State -> Int -> Text -> Turn -> Acp.Call -> (State, [Command])
follow state number sessionId turn notification = case Acp.update sessionId notification of
  Acp.AgentText text -> signal state number sessionId turn (Turn.TextStreamed text)
  Acp.Tool tool -> signal state number sessionId turn (Turn.ToolReported tool)
  Acp.Unrelated -> (state, [])

finished :: State -> Int -> Text -> Turn -> Value -> (State, [Command])
finished state number sessionId turn result =
  signal state number sessionId turn $ case Acp.turnStopped result of
    Right () -> Turn.Finished {sessionId, summary = Nothing}
    Left failure -> Turn.Broke failure

answered :: State -> Value -> (State, [Command])
answered state result = case state.phase of
  OpeningSession _ ->
    either (halt state) (opened state) (Acp.sessionId state.prompt.sessionId result)
  SelectingMode {sessionId, turn} -> chooseModel state sessionId turn
  SelectingModel {sessionId, turn} -> ask state sessionId turn
  Prompting {id = number, sessionId, turn} -> finished state number sessionId turn result
  Deciding {} -> (state, [])
  Halted _ -> (state, [])

awaited :: Phase -> Maybe Int
awaited = \case
  OpeningSession number -> Just number
  SelectingMode {id = number} -> Just number
  SelectingModel {id = number} -> Just number
  Prompting {id = number} -> Just number
  Deciding {} -> Nothing
  Halted _ -> Nothing

serve :: State -> Value -> Acp.Call -> (State, [Command])
serve state requestId call = case (state.phase, Acp.interactionOfRequest call) of
  (phase@Prompting {}, Just interaction) ->
    (state {phase = Deciding {requestId, call, interaction, resume = phase}}, [])
  _ -> (state, [send (Codex.methodNotSupported requestId)])

receive :: State -> Codex.Incoming -> (State, [Command])
receive state incoming = case (state.phase, incoming) of
  (Deciding {}, _) -> (state, [])
  (Halted _, _) -> (state, [])
  (_, Codex.ServerRequest {requestId, call}) -> serve state requestId call
  (Prompting {id = number, sessionId, turn}, Codex.Notification notification) ->
    follow state number sessionId turn notification
  (_, Codex.Notification _) -> (state, [])
  (phase, Codex.Response {id = number, outcome})
    | awaited phase == Just number -> case outcome of
        Right result -> answered state result
        Left failure -> halt state (Acp.describeError failure)
  (_, Codex.Response {}) -> violation state "unexpected RPC response id"

step :: State -> Input -> (State, [Command])
step state event = case (state.phase, event) of
  (phase, Received json) -> case Codex.classify json of
    Right incoming -> receive state incoming
    Left failure -> case phase of
      Deciding {} -> (state, [])
      Halted _ -> (state, [])
      _ -> halt state failure
  (Deciding {requestId, call, resume}, Decided response) ->
    ( state {phase = resume}
    , [send (Codex.resultResponse requestId (Acp.serverResponse call response))]
    )
  _ -> (state, [])

need :: State -> Need
need state = case state.phase of
  Halted outcome -> Halt outcome
  Deciding {interaction} -> Decision interaction
  OpeningSession _ -> Message
  SelectingMode {} -> Message
  SelectingModel {} -> Message
  Prompting {} -> Message
