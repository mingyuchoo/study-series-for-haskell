module Infrastructure.TurnDriver
  ( run
  , withPrompt
  , overRpc
  ) where

import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion)
import Chat.Prompt (Prompt)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.JsonConnection (JsonConnection)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.SystemPrompt qualified as SystemPrompt
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Protocol.CodexRpc (CodexRpc)
import Protocol.Machine (Command (..), Input (..), Need (..))

profileBusy :: Event
profileBusy = Event.Status "Waiting for the provider profile to become available"

run
  :: JsonConnection
  -> Operator IO
  -> (state -> Input -> (state, [Command]))
  -> (state -> Need)
  -> (state, [Command])
  -> IO (Either Error Completion)
run connection operator step need = runExceptT . interpret
  where
    perform = \case
      Send message -> ExceptT (JsonConnection.send connection message)
      Emit event -> lift (operator.emit event)
      CloseInput -> lift (JsonConnection.closeInput connection)
    interpret (state, commands) = do
      mapM_ perform commands
      let advance = interpret . step state
      case need state of
        Halt outcome -> except outcome
        Message -> ExceptT (JsonConnection.receive connection) >>= advance . Received
        Decision request -> lift (operator.respond request) >>= advance . Decided
        Exit -> lift (JsonConnection.finish connection) >>= advance . Exited

withPrompt
  :: RuntimeContext
  -> Prompt
  -> Operator IO
  -> (Scope -> Prompt -> IO (Either Error Completion))
  -> IO (Either Error Completion)
withPrompt context prompt operator use =
  RuntimeContext.runTurn context (operator.emit profileBusy) $ \scope ->
    SystemPrompt.attach context.profile prompt >>= either (pure . Left) (use scope)

overRpc
  :: ( RuntimeContext
       -> (Rpc -> IO (Either Error Completion))
       -> Scope
       -> IO (Either Error Completion)
     )
  -> (CodexRpc -> Text -> Prompt -> (state, [Command]))
  -> (state -> Input -> (state, [Command]))
  -> (state -> Need)
  -> RuntimeContext
  -> Prompt
  -> Operator IO
  -> IO (Either Error Completion)
overRpc withConnection start step need context prompt operator =
  withPrompt context prompt operator $ \scope configured ->
    withConnection context (converse configured) scope
  where
    converse configured rpc = do
      book <- Rpc.book rpc
      run (Rpc.connection rpc) operator step need $
        start book (Text.pack context.cwd) configured
