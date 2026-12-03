module Infrastructure.Rpc
  ( Rpc
  , Serve
  , connect
  , open
  , connection
  , book
  , request
  , requestOutcome
  , notify
  , nextNotification
  ) where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT)
import Data.Aeson (Value)
import Data.Bifunctor (first)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Infrastructure.JsonConnection (JsonConnection)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.CodexProtocol qualified as Codex
import Protocol.CodexRpc (CodexRpc)
import Protocol.CodexRpc qualified as CodexRpc

data Rpc = Rpc
  { connection :: JsonConnection
  , seal :: Value -> Value
  , book :: IORef CodexRpc
  }

type Serve = Value -> Codex.Call -> Value

connectSealed :: (Value -> Value) -> JsonConnection -> IO Rpc
connectSealed seal connected = do
  ledger <- newIORef CodexRpc.empty
  pure Rpc {connection = connected, seal, book = ledger}

connect :: JsonConnection -> IO Rpc
connect = connectSealed id

open
  :: RuntimeContext
  -> [Text]
  -> (Value -> Value)
  -> (Rpc -> ExceptT Error IO ())
  -> (Rpc -> IO (Either Error a))
  -> Scope
  -> IO (Either Error a)
open context arguments seal handshake operation scope = runExceptT $ do
  process <- ExceptT (RuntimeContext.spawn context scope arguments)
  rpc <- lift (JsonConnection.start scope context.parallel process >>= connectSealed seal)
  handshake rpc
  ExceptT (operation rpc)

send :: Rpc -> Value -> IO (Either Error ())
send rpc message = JsonConnection.send rpc.connection (rpc.seal message)

connection :: Rpc -> JsonConnection
connection rpc = rpc.connection

book :: Rpc -> IO CodexRpc
book rpc = readIORef rpc.book

receive :: Rpc -> IO (Either Error Codex.Incoming)
receive rpc = (>>= Codex.classify) <$> JsonConnection.receive rpc.connection

defer :: Rpc -> Codex.Call -> IO (Either Error ())
defer rpc call = do
  current <- readIORef rpc.book
  traverse (writeIORef rpc.book) (CodexRpc.defer current call)

serving
  :: Rpc -> Serve -> (Codex.Incoming -> IO (Either Error (Maybe a))) -> IO (Either Error a)
serving rpc serve handle = runExceptT loop
  where
    loop = do
      incoming <- ExceptT (receive rpc)
      handled <- case incoming of
        Codex.ServerRequest {requestId, call} ->
          Nothing <$ ExceptT (send rpc (serve requestId call))
        _ -> ExceptT (handle incoming)
      maybe loop pure handled

unexpected :: IO (Either Error a)
unexpected = pure (Error.violation "unexpected RPC response id")

awaitResponse :: Rpc -> Serve -> Int -> IO (Either Error (Either Codex.RpcError Value))
awaitResponse rpc serve expected = serving rpc serve $ \case
  Codex.Response {id = number, outcome} | number == expected -> pure (Right (Just outcome))
  Codex.Notification call -> (Nothing <$) <$> defer rpc call
  _ -> unexpected

requestOutcome
  :: Rpc -> Serve -> Codex.Call -> IO (Either Error (Either Codex.RpcError Value))
requestOutcome rpc serve call = do
  current <- readIORef rpc.book
  let (next, number, message) = CodexRpc.request current call
  writeIORef rpc.book next
  sent <- send rpc message
  either (pure . Left) (const (awaitResponse rpc serve number)) sent

request :: Rpc -> Serve -> Codex.Call -> IO (Either Error Value)
request rpc serve call = (>>= first Codex.describeError) <$> requestOutcome rpc serve call

notify :: Rpc -> Codex.Call -> IO (Either Error ())
notify rpc call = send rpc (Codex.notification call)

receiveNotification :: Rpc -> Serve -> IO (Either Error Codex.Call)
receiveNotification rpc serve = serving rpc serve $ \case
  Codex.Notification call -> pure (Right (Just call))
  _ -> unexpected

nextNotification :: Rpc -> Serve -> IO (Either Error Codex.Call)
nextNotification rpc serve = do
  current <- readIORef rpc.book
  case CodexRpc.take current of
    Just (call, rest) -> writeIORef rpc.book rest >> pure (Right call)
    Nothing -> receiveNotification rpc serve
