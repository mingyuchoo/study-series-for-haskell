module Infrastructure.CodexAccount
  ( make
  ) where

import Application.Roles.AccountKeeper (AccountKeeper (AccountKeeper))
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Functor (void)
import Data.Text (Text)
import Identity.AuthStatus (AuthStatus)
import Identity.Model (Model)
import Identity.SignIn (SignIn)
import Identity.SignIn qualified as SignIn
import Infrastructure.CodexConnection qualified as CodexConnection
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.SignInDriver qualified as SignInDriver
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Provider qualified as Provider
import Protocol.CodexProtocol qualified as Codex

progress :: Rpc -> Text -> IO (Either Error (Maybe SignIn.Signal))
progress rpc loginId = runExceptT $ do
  call <- ExceptT (Rpc.nextNotification rpc CodexConnection.refuse)
  case Codex.loginProgress loginId call of
    Codex.Waiting -> pure Nothing
    Codex.Succeeded -> Just . SignIn.StatusRead <$> ExceptT (CodexConnection.readAccount rpc)
    Codex.Rejected reason -> pure (Just (SignIn.Broke (Error.LoginFailed reason)))

awaitLogin :: Rpc -> (Event -> IO ()) -> Text -> SignIn -> IO (Either Error AuthStatus)
awaitLogin rpc emit loginId state = case SignIn.outcome state of
  Just outcome -> pure outcome
  Nothing -> do
    progressed <- progress rpc loginId
    next <- case progressed of
      Right Nothing -> pure state
      Right (Just signal) -> SignInDriver.advance emit state signal
      Left failure -> SignInDriver.advance emit state (SignIn.Broke failure)
    awaitLogin rpc emit loginId next

login :: Bool -> (Event -> IO ()) -> Rpc -> IO (Either Error AuthStatus)
login deviceCode emit rpc = runExceptT $ do
  result <- ExceptT (Rpc.request rpc CodexConnection.refuse (Codex.loginStart deviceCode))
  started <- except (Codex.loginStarted deviceCode result)
  offered <-
    lift . SignInDriver.advance emit SignIn.start $
      SignIn.LinkOffered {url = started.url, code = started.userCode}
  ExceptT (awaitLogin rpc emit started.loginId offered)

logout :: Rpc -> IO (Either Error ())
logout rpc = void <$> Rpc.request rpc CodexConnection.refuse Codex.logout

collectModels :: Rpc -> Maybe Text -> [Model] -> ExceptT Error IO [Model]
collectModels rpc cursor collected = do
  result <- ExceptT (Rpc.request rpc CodexConnection.refuse (Codex.modelList cursor))
  page <- except (Codex.modelPage result)
  let gathered = reverse page.models <> collected
  next <- except (Codex.nextCursor cursor (length gathered) page)
  case next of
    Nothing -> pure (reverse gathered)
    Just _ -> collectModels rpc next gathered

make :: RuntimeContext -> AccountKeeper IO
make context =
  AccountKeeper
    { provider = Provider.Codex
    , login = \deviceCode emit -> run (login deviceCode emit)
    , status = run CodexConnection.readAccount
    , logout = run logout
    , models = run (\rpc -> runExceptT (collectModels rpc Nothing []))
    }
  where
    run :: (Rpc -> IO (Either Error a)) -> IO (Either Error a)
    run = RuntimeContext.runExclusive context . CodexConnection.withConnection context
