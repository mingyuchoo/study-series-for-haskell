module Infrastructure.AntigravityConnection
  ( refuse
  , withConnection
  , readAccount
  ) where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus)
import Infrastructure.CodexConnection qualified as CodexConnection
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Profile qualified as Profile
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Protocol.AntigravityProtocol qualified as Acp

refuse :: Rpc.Serve
refuse = CodexConnection.refuse

connect :: RuntimeContext -> Scope -> IO (Either Error Rpc)
connect context scope = runExceptT $ do
  process <-
    ExceptT . RuntimeContext.spawn context scope $
      Acp.acpArguments (Text.pack (Profile.home context.profile))
  rpc <-
    lift
      (JsonConnection.start scope context.parallel process >>= Rpc.connectSealed Acp.envelope)
  result <- ExceptT (Rpc.request rpc refuse (Acp.initialize context.clientVersion))
  except (Acp.initialized result)
  pure rpc

withConnection
  :: RuntimeContext -> (Rpc -> IO (Either Error a)) -> Scope -> IO (Either Error a)
withConnection context operation scope = connect context scope >>= either (pure . Left) operation

readAccount :: Rpc -> IO (Either Error AuthStatus)
readAccount rpc = (>>= Acp.accountStatus) <$> Rpc.requestOutcome rpc refuse Acp.sessionList
