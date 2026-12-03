module Infrastructure.ClaudeAccount
  ( make
  ) where

import Application.Roles.AccountKeeper (AccountKeeper (AccountKeeper))
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.ByteString (ByteString)
import Data.Text.Encoding (decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Identity.AuthStatus (AuthStatus)
import Identity.SignIn (SignIn)
import Identity.SignIn qualified as SignIn
import Infrastructure.ClaudeCli qualified as ClaudeCli
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Process (Process)
import Infrastructure.Process qualified as Process
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.SignInDriver qualified as SignInDriver
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Provider qualified as Provider
import Protocol.AuthorizationUrl qualified as AuthorizationUrl
import Protocol.ClaudeProtocol qualified as Claude
import Protocol.JsonLine qualified as JsonLine

data Streams = Streams
  { stdoutOpen :: Bool
  , stderrOpen :: Bool
  }

offered :: ByteString -> Maybe SignIn.Signal
offered line = do
  url <- AuthorizationUrl.claudeLoginUrl (decodeUtf8With lenientDecode line)
  pure SignIn.LinkOffered {url, code = Nothing}

followLogin
  :: LineChannel -> (Event -> IO ()) -> SignIn -> Streams -> IO (Either Error SignIn)
followLogin channel emit state streams
  | not (streams.stdoutOpen || streams.stderrOpen) = pure (Right state)
  | otherwise = do
      item <- LineChannel.next channel
      case item of
        LineChannel.Line _ line -> do
          next <- maybe (pure state) (SignInDriver.advance emit state) (offered line)
          followLogin channel emit next streams
        LineChannel.Closed LineChannel.Stdout ->
          followLogin channel emit state streams {stdoutOpen = False}
        LineChannel.Closed LineChannel.Stderr ->
          followLogin channel emit state streams {stderrOpen = False}
        LineChannel.Failed failure -> pure (Left failure)

loginFailed :: Error
loginFailed = Error.LoginFailed "Claude login failed; retry in a local browser"

exitSignal :: Process -> IO SignIn.Signal
exitSignal process = do
  exited <- Process.awaitSuccess process
  pure $ case exited of
    Right () -> SignIn.RuntimeSucceeded
    Left (Error.ProcessFailed _) -> SignIn.Broke loginFailed
    Left Error.ProcessTerminated -> SignIn.Broke loginFailed
    Left failure -> SignIn.Broke failure

verify :: RuntimeContext -> Scope -> (Event -> IO ()) -> SignIn -> IO SignIn
verify context scope emit = \case
  SignIn.Verifying -> do
    status <- ClaudeCli.readStatus context scope
    SignInDriver.advance emit SignIn.Verifying (either SignIn.Broke SignIn.StatusRead status)
  state -> pure state

login :: RuntimeContext -> (Event -> IO ()) -> Scope -> IO (Either Error AuthStatus)
login context emit scope = runExceptT $ do
  process <- ExceptT (RuntimeContext.spawn context scope Claude.loginArguments)
  lift (Process.closeStdin process)
  channel <- lift (LineChannel.start scope JsonLine.maxBytes (const True) process)
  followed <-
    ExceptT
      (followLogin channel emit SignIn.start Streams {stdoutOpen = True, stderrOpen = True})
  exited <- lift (exitSignal process >>= SignInDriver.advance emit followed)
  verified <- lift (verify context scope emit exited)
  except (SignIn.conclude Provider.Claude verified)

logout :: RuntimeContext -> Scope -> IO (Either Error ())
logout context scope = runExceptT $ do
  (_, exitCode) <- ExceptT (ClaudeCli.runToCompletion context scope Claude.logoutArguments)
  except (succeeded exitCode)
  where
    succeeded code
      | code == 0 = Right ()
      | otherwise = Left (Error.ProcessFailed code)

make :: RuntimeContext -> AccountKeeper IO
make context =
  AccountKeeper
    { provider = Provider.Claude
    , login = \_ emit -> RuntimeContext.runExclusive context (login context emit)
    , status = RuntimeContext.runExclusive context (ClaudeCli.readStatus context)
    , logout = RuntimeContext.runExclusive context (logout context)
    , models = pure (Right Claude.models)
    }
