module Protocol.CodexTurn
  ( Phase (..)
  , State (..)
  , Input (..)
  , Command (..)
  , Need (..)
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
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Provider qualified as Provider
import Protocol.CodexProtocol qualified as Codex
import Protocol.CodexRpc (CodexRpc)
import Protocol.CodexRpc qualified as CodexRpc

data Phase
  = CheckingAccount Int
  | OpeningThread Int
  | StartingTurn {id :: Int, threadId :: Text, turn :: Turn}
  | Following {threadId :: Text, turnId :: Text, turn :: Turn}
  | Deciding
      { requestId :: Value
      , call :: Codex.Call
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

data Input
  = Received Value
  | Decided Interaction.Response
  deriving stock (Eq, Show)

data Command
  = Send Value
  | Emit Event
  deriving stock (Eq, Show)

data Need
  = Message
  | Decision Interaction.Request
  | Halt (Either Error Completion)
  deriving stock (Eq, Show)

halt :: State -> Error -> (State, [Command])
halt state failure = (state {phase = Halted (Left failure)}, [])

violation :: State -> Text -> (State, [Command])
violation state reason = halt state (Error.ProtocolViolation reason)

invoke :: State -> Codex.Call -> (Int -> Phase) -> (State, [Command])
invoke state call next = (state {rpc, phase = next number}, [Send json])
  where
    (rpc, number, json) = CodexRpc.request state.rpc call

start :: CodexRpc -> Text -> Prompt -> (State, [Command])
start rpc cwd prompt =
  invoke
    State {phase = Halted (Left Error.Cancelled), rpc, cwd, prompt}
    Codex.accountRead
    CheckingAccount

signalOf :: Text -> Codex.TurnEvent -> Maybe Turn.Signal
signalOf thread = \case
  Codex.AgentText text -> Just (Turn.TextStreamed text)
  Codex.Tool tool -> Just (Turn.ToolReported tool)
  Codex.TurnCompleted -> Just Turn.Finished {sessionId = thread, summary = Nothing}
  Codex.TurnFailed reason -> Just (Turn.Broke (Error.TurnFailed reason))
  Codex.Unrelated -> Nothing

settle :: State -> Text -> Text -> Turn -> [Event] -> (State, [Command])
settle state threadId turnId turn events = (state {phase}, map Emit events)
  where
    phase = maybe Following {threadId, turnId, turn} Halted (Turn.outcome turn)

follow :: State -> Text -> Text -> Turn -> Codex.Call -> (State, [Command])
follow state threadId turnId turn notification =
  case signalOf threadId (Codex.turnEvent threadId turnId notification) of
    Nothing -> (state, [])
    Just signal -> uncurry (settle state threadId turnId) (Turn.step turn signal)

drain :: (State, [Command]) -> (State, [Command])
drain (state, commands) = case state.phase of
  Following {threadId, turnId, turn} -> case CodexRpc.take state.rpc of
    Nothing -> (state, commands)
    Just (notification, rpc) ->
      let (next, more) = follow state {rpc} threadId turnId turn notification
       in drain (next, commands <> more)
  _ -> (state, commands)

checked :: State -> AuthStatus -> (State, [Command])
checked state status
  | status.authenticated =
      invoke state (Codex.threadOpen state.cwd state.prompt) OpeningThread
  | otherwise = halt state (Error.SignedOut Provider.Codex)

opened :: State -> Text -> (State, [Command])
opened state threadId = (next, map Emit events <> commands)
  where
    (turn, events) = Turn.step Turn.start (Turn.SessionOpened threadId)
    (next, commands) =
      invoke
        state {rpc = CodexRpc.discard state.rpc}
        (Codex.turnStart threadId state.prompt.text)
        (\number -> StartingTurn {id = number, threadId, turn})

started :: State -> Text -> Turn -> Text -> (State, [Command])
started state threadId turn turnId = drain (state {phase = Following {threadId, turnId, turn}}, [])

answered :: State -> Value -> (State, [Command])
answered state result = case state.phase of
  CheckingAccount _ -> continue (checked state <$> Codex.accountStatus result)
  OpeningThread _ -> continue (opened state <$> Codex.threadId result)
  StartingTurn {threadId, turn} -> continue (started state threadId turn <$> Codex.turnId result)
  Following {} -> (state, [])
  Deciding {} -> (state, [])
  Halted _ -> (state, [])
  where
    continue = either (halt state) id

awaited :: Phase -> Maybe Int
awaited = \case
  CheckingAccount number -> Just number
  OpeningThread number -> Just number
  StartingTurn {id = number} -> Just number
  Following {} -> Nothing
  Deciding {} -> Nothing
  Halted _ -> Nothing

serve :: State -> Value -> Codex.Call -> (State, [Command])
serve state requestId call = case (state.phase, Codex.interactionOfRequest call) of
  (CheckingAccount _, _) -> refuse
  (phase, Right (Just interaction)) ->
    (state {phase = Deciding {requestId, call, interaction, resume = phase}}, [])
  (_, Right Nothing) -> refuse
  (_, Left _) -> refuse
  where
    refuse = (state, [Send (Codex.methodNotSupported requestId)])

receive :: State -> Codex.Incoming -> (State, [Command])
receive state incoming = case (state.phase, incoming) of
  (Deciding {}, _) -> (state, [])
  (Halted _, _) -> (state, [])
  (_, Codex.ServerRequest {requestId, call}) -> serve state requestId call
  (Following {threadId, turnId, turn}, Codex.Notification notification) ->
    follow state threadId turnId turn notification
  (_, Codex.Notification notification) -> case CodexRpc.defer state.rpc notification of
    Right rpc -> (state {rpc}, [])
    Left failure -> halt state failure
  (phase, Codex.Response {id = number, outcome})
    | awaited phase == Just number -> case outcome of
        Right result -> answered state result
        Left failure -> halt state (Codex.describeError failure)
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
    , [Send (Codex.resultResponse requestId (Codex.serverResponse call response))]
    )
  (_, Decided _) -> (state, [])

need :: State -> Need
need state = case state.phase of
  Halted outcome -> Halt outcome
  Deciding {interaction} -> Decision interaction
  CheckingAccount _ -> Message
  OpeningThread _ -> Message
  StartingTurn {} -> Message
  Following {} -> Message
