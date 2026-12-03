module Infrastructure.AntigravityConnection
  ( refuse
  , withConnection
  , readAccount
  ) where

import Control.Monad.Trans.Except (ExceptT (ExceptT), except)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus)
import Infrastructure.CodexConnection qualified as CodexConnection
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

withConnection
  :: RuntimeContext -> (Rpc -> IO (Either Error a)) -> Scope -> IO (Either Error a)
withConnection context = Rpc.open context arguments Acp.envelope $ \rpc -> do
  result <- ExceptT (Rpc.request rpc refuse (Acp.initialize context.clientVersion))
  except (Acp.initialized result)
  where
    arguments = Acp.acpArguments (Text.pack (Profile.home context.profile))

readAccount :: Rpc -> IO (Either Error AuthStatus)
readAccount rpc = (>>= Acp.accountStatus) <$> Rpc.requestOutcome rpc refuse Acp.sessionList
