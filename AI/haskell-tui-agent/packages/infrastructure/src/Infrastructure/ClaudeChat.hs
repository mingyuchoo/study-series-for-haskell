module Infrastructure.ClaudeChat
  ( make
  ) where

import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion)
import Chat.Prompt (Prompt)
import Control.Exception (IOException, bracket, try)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.ByteString qualified as ByteString
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus qualified as AuthStatus
import Infrastructure.ClaudeCli qualified as ClaudeCli
import Infrastructure.JsonConnection (JsonConnection)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Profile qualified as Profile
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.SystemPrompt qualified as SystemPrompt
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Protocol.ClaudeProtocol qualified as Claude
import Protocol.ClaudeTurn qualified as Machine
import Protocol.JsonLine qualified as JsonLine
import System.Directory (removePathForcibly)
import System.IO (hClose, openBinaryTempFile)

profileBusy :: Event
profileBusy = Event.Status "Waiting for the provider profile to become available"

createMcpConfig :: FilePath -> IO FilePath
createMcpConfig home = do
  (path, handle) <- openBinaryTempFile home "mcp-.json"
  ByteString.hPut handle (JsonLine.encode Claude.emptyMcpConfig)
  hClose handle
  pure path

withMcpConfig :: RuntimeContext -> (Text -> IO (Either Error a)) -> IO (Either Error a)
withMcpConfig context operation = do
  attempted <-
    try . bracket (createMcpConfig (Profile.home context.profile)) removePathForcibly $
      operation . Text.pack
  pure $ case attempted of
    Left (failure :: IOException) -> Left (Error.ProfileUnavailable (Text.pack (show failure)))
    Right outcome -> outcome

perform :: JsonConnection -> Operator IO -> Machine.Command -> ExceptT Error IO ()
perform connection operator = \case
  Machine.Send message -> ExceptT (JsonConnection.send connection message)
  Machine.Emit event -> lift (operator.emit event)
  Machine.CloseInput -> lift (JsonConnection.closeInput connection)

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
    Machine.Exit -> lift (JsonConnection.finish connection) >>= advance . Machine.Exited
  where
    advance = interpret connection operator . Machine.step state

runTurn
  :: RuntimeContext -> Scope -> Prompt -> Operator IO -> Text -> IO (Either Error Completion)
runTurn context scope prompt operator mcpConfig = runExceptT $ do
  process <-
    ExceptT (RuntimeContext.spawn context scope (Claude.turnArguments mcpConfig prompt))
  connection <- lift (JsonConnection.start scope context.parallel process)
  interpret connection operator (Machine.start prompt)

answer :: RuntimeContext -> Prompt -> Operator IO -> IO (Either Error Completion)
answer context prompt operator =
  RuntimeContext.runTurn context (operator.emit profileBusy) $ \scope -> runExceptT $ do
    configured <- ExceptT (SystemPrompt.attach context.profile prompt)
    status <- ExceptT (ClaudeCli.readStatus context scope)
    except (AuthStatus.requireSignedIn Provider.Claude status)
    ExceptT (withMcpConfig context (runTurn context scope configured operator))

make :: RuntimeContext -> Agent IO
make context = Agent {provider = Provider.Claude, prompt = answer context}
