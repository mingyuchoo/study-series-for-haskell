module Infrastructure.AntigravityChat
  ( make
  ) where

import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion)
import Chat.Prompt (Prompt)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Text qualified as Text
import Infrastructure.AntigravityConnection qualified as AntigravityConnection
import Infrastructure.JsonConnection (JsonConnection)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.SystemPrompt qualified as SystemPrompt
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Protocol.AntigravityTurn qualified as Machine

profileBusy :: Event
profileBusy = Event.Status "Waiting for the provider profile to become available"

perform :: JsonConnection -> Operator IO -> Machine.Command -> ExceptT Error IO ()
perform connection operator = \case
  Machine.Send message -> ExceptT (JsonConnection.send connection message)
  Machine.Emit event -> lift (operator.emit event)

interpret
  :: JsonConnection
  -> Operator IO
  -> (Machine.State, [Machine.Command])
  -> ExceptT Error IO Completion
interpret connection operator (state, commands) = do
  mapM_ (perform connection operator) commands
  case Machine.need state of
    Machine.Halt outcome -> except outcome
    Machine.Message -> ExceptT (JsonConnection.receive connection) >>= advance . Machine.Received
    Machine.Decision request -> lift (operator.respond request) >>= advance . Machine.Decided
  where
    advance = interpret connection operator . Machine.step state

runTurn :: RuntimeContext -> Prompt -> Operator IO -> Rpc -> IO (Either Error Completion)
runTurn context prompt operator rpc = do
  book <- Rpc.book rpc
  runExceptT . interpret (Rpc.connection rpc) operator $
    Machine.start book (Text.pack context.cwd) prompt

answer :: RuntimeContext -> Prompt -> Operator IO -> IO (Either Error Completion)
answer context prompt operator =
  RuntimeContext.runTurn context (operator.emit profileBusy) $ \scope ->
    SystemPrompt.attach context.profile prompt >>= \case
      Left failure -> pure (Left failure)
      Right configured ->
        AntigravityConnection.withConnection context (runTurn context configured operator) scope

make :: RuntimeContext -> Agent IO
make context = Agent {provider = Provider.Antigravity, prompt = answer context}
