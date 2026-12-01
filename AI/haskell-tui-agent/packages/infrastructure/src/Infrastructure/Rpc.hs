module Infrastructure.Rpc
  ( Rpc
  , Serve
  , maxPending
  , connect
  , connectSealed
  , connection
  , book
  , request
  , requestOutcome
  , discardPending
  , notify
  , nextNotification
  ) where

import Data.Aeson (Value)
import Data.Bifunctor (first)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Infrastructure.JsonConnection (JsonConnection)
import Infrastructure.JsonConnection qualified as JsonConnection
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

maxPending :: Int
maxPending = CodexRpc.maxPending

violation :: Text -> Either Error a
violation = Left . Error.ProtocolViolation

connectSealed :: (Value -> Value) -> JsonConnection -> IO Rpc
connectSealed seal connected = do
  ledger <- newIORef CodexRpc.empty
  pure Rpc {connection = connected, seal, book = ledger}

connect :: JsonConnection -> IO Rpc
connect = connectSealed id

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

answer :: Rpc -> Serve -> Value -> Codex.Call -> IO (Either Error ())
answer rpc serve requestId call = send rpc (serve requestId call)

awaitResponse :: Rpc -> Serve -> Int -> IO (Either Error (Either Codex.RpcError Value))
awaitResponse rpc serve expected = do
  received <- receive rpc
  case received of
    Left failure -> pure (Left failure)
    Right Codex.Response {id = number, outcome}
      | number == expected -> pure (Right outcome)
      | otherwise -> pure (violation "unexpected RPC response id")
    Right (Codex.Notification call) -> defer rpc call >>= continue
    Right Codex.ServerRequest {requestId, call} -> answer rpc serve requestId call >>= continue
  where
    continue = either (pure . Left) (const (awaitResponse rpc serve expected))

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

discardPending :: Rpc -> IO ()
discardPending rpc = modifyIORef' rpc.book CodexRpc.discard

notify :: Rpc -> Codex.Call -> IO (Either Error ())
notify rpc call = send rpc (Codex.notification call)

receiveNotification :: Rpc -> Serve -> IO (Either Error Codex.Call)
receiveNotification rpc serve = do
  received <- receive rpc
  case received of
    Left failure -> pure (Left failure)
    Right (Codex.Notification call) -> pure (Right call)
    Right Codex.Response {} -> pure (violation "unexpected RPC response id")
    Right Codex.ServerRequest {requestId, call} ->
      answer rpc serve requestId call
        >>= either (pure . Left) (const (receiveNotification rpc serve))

nextNotification :: Rpc -> Serve -> IO (Either Error Codex.Call)
nextNotification rpc serve = do
  current <- readIORef rpc.book
  case CodexRpc.take current of
    Just (call, rest) -> writeIORef rpc.book rest >> pure (Right call)
    Nothing -> receiveNotification rpc serve
