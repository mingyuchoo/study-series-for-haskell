module Infrastructure.CodexConnection
  ( refuse
  , withConnection
  , readAccount
  ) where

import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Functor (void)
import Identity.AuthStatus (AuthStatus)
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Protocol.CodexProtocol qualified as Codex

refuse :: Rpc.Serve
refuse requestId _ = Codex.methodNotSupported requestId

withConnection
  :: RuntimeContext -> (Rpc -> IO (Either Error a)) -> Scope -> IO (Either Error a)
withConnection context = Rpc.open context Codex.appServerArguments id $ \rpc -> do
  void (ExceptT (Rpc.request rpc refuse (Codex.initialize context.clientVersion)))
  ExceptT (Rpc.notify rpc Codex.initialized)

readAccount :: Rpc -> IO (Either Error AuthStatus)
readAccount rpc = runExceptT $ do
  result <- ExceptT (Rpc.request rpc refuse Codex.accountRead)
  except (Codex.accountStatus result)
