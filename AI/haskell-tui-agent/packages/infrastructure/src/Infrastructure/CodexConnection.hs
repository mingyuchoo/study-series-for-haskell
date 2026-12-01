module Infrastructure.CodexConnection
  ( refuse
  , connect
  , withConnection
  , readAccount
  ) where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Identity.AuthStatus (AuthStatus)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Protocol.CodexProtocol qualified as Codex

refuse :: Rpc.Serve
refuse requestId _ = Codex.methodNotSupported requestId

connect :: RuntimeContext -> Scope -> IO (Either Error Rpc)
connect context scope = runExceptT $ do
  process <- ExceptT (RuntimeContext.spawn context scope Codex.appServerArguments)
  rpc <- lift (JsonConnection.start scope context.parallel process >>= Rpc.connect)
  _ <- ExceptT (Rpc.request rpc refuse (Codex.initialize context.clientVersion))
  ExceptT (Rpc.notify rpc Codex.initialized)
  pure rpc

withConnection
  :: RuntimeContext -> (Rpc -> IO (Either Error a)) -> Scope -> IO (Either Error a)
withConnection context operation scope = connect context scope >>= either (pure . Left) operation

readAccount :: Rpc -> IO (Either Error AuthStatus)
readAccount rpc = runExceptT $ do
  result <- ExceptT (Rpc.request rpc refuse Codex.accountRead)
  except (Codex.accountStatus result)
