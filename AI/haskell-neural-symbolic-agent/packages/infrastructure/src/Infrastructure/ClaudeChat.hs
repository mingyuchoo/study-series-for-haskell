module Infrastructure.ClaudeChat
  ( make
  ) where

import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator)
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
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Profile qualified as Profile
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.TurnDriver qualified as TurnDriver
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Protocol.ClaudeProtocol qualified as Claude
import Protocol.ClaudeTurn qualified as Machine
import Protocol.JsonLine qualified as JsonLine
import System.Directory (removePathForcibly)
import System.IO (hClose, openBinaryTempFile)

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

runTurn
  :: RuntimeContext -> Scope -> Prompt -> Operator IO -> Text -> IO (Either Error Completion)
runTurn context scope prompt operator mcpConfig = runExceptT $ do
  process <-
    ExceptT (RuntimeContext.spawn context scope (Claude.turnArguments mcpConfig prompt))
  connection <- lift (JsonConnection.start scope context.parallel process)
  ExceptT
    (TurnDriver.run connection operator Machine.step Machine.need (Machine.start prompt))

answer :: RuntimeContext -> Prompt -> Operator IO -> IO (Either Error Completion)
answer context prompt operator =
  TurnDriver.withPrompt context prompt operator $ \scope configured -> runExceptT $ do
    status <- ExceptT (ClaudeCli.readStatus context scope)
    except (AuthStatus.requireSignedIn Provider.Claude status)
    ExceptT (withMcpConfig context (runTurn context scope configured operator))

make :: RuntimeContext -> Agent IO
make context = Agent {provider = Provider.Claude, prompt = answer context}
