module Infrastructure.AntigravityAccount
  ( make
  ) where

import Application.Roles.AccountKeeper (AccountKeeper (AccountKeeper))
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.Aeson (Value)
import Data.Bifunctor (first)
import Data.Functor (void)
import Data.Text (Text)
import Data.Text qualified as Text
import Identity.AuthStatus (AuthStatus)
import Identity.Model (Model)
import Identity.SignIn (SignIn)
import Identity.SignIn qualified as SignIn
import Infrastructure.AntigravityConnection qualified as AntigravityConnection
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.SignInDriver qualified as SignInDriver
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Protocol.AntigravityProtocol qualified as Acp

browserOpened :: Event
browserOpened = Event.Status "Antigravity opened your browser; finish the Google sign-in there"

request :: Rpc -> Acp.Call -> IO (Either Error Value)
request rpc call =
  (>>= first Acp.describeError) <$> Rpc.requestOutcome rpc AntigravityConnection.refuse call

authorize :: Rpc -> (Event -> IO ()) -> IO SignIn.Signal
authorize rpc emit = do
  emit browserOpened
  authenticated <- request rpc Acp.authenticate
  pure $ case authenticated of
    Left (Error.SignedOut _) -> SignIn.Broke (Error.LoginFailed "Google sign-in was not completed")
    _ -> SignIn.RuntimeSucceeded

verify :: Rpc -> SignIn -> IO SignIn.Signal
verify rpc = \case
  SignIn.Verifying -> either SignIn.Broke SignIn.StatusRead <$> AntigravityConnection.readAccount rpc
  _ -> pure SignIn.RuntimeSucceeded

signIn :: Rpc -> (Event -> IO ()) -> SignIn -> IO (Either Error AuthStatus)
signIn rpc emit state = do
  authorized <- authorize rpc emit >>= SignInDriver.advance emit state
  verified <- verify rpc authorized >>= SignInDriver.advance emit authorized
  pure (SignIn.conclude Provider.Antigravity verified)

login :: (Event -> IO ()) -> Rpc -> IO (Either Error AuthStatus)
login emit rpc = runExceptT $ do
  status <- ExceptT (AntigravityConnection.readAccount rpc)
  let state = SignIn.resume status
  ExceptT (maybe (signIn rpc emit state) pure (SignIn.outcome state))

logout :: Rpc -> IO (Either Error ())
logout rpc = void <$> request rpc Acp.logout

models :: Text -> Rpc -> IO (Either Error [Model])
models cwd rpc = runExceptT $ do
  session <- ExceptT (request rpc (Acp.sessionOpen cwd Nothing))
  sessionId <- except (Acp.sessionId Nothing session)
  lift (void (request rpc (Acp.sessionClose sessionId)))
  pure (Acp.models session)

make :: RuntimeContext -> AccountKeeper IO
make context =
  AccountKeeper
    { provider = Provider.Antigravity
    , login = \_ emit -> run (login emit)
    , status = run AntigravityConnection.readAccount
    , logout = run logout
    , models = run (models (Text.pack context.cwd))
    }
  where
    run :: (Rpc -> IO (Either Error a)) -> IO (Either Error a)
    run = RuntimeContext.runExclusive context . AntigravityConnection.withConnection context
