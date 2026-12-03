module Infrastructure.JsonConnection
  ( JsonConnection
  , start
  , startWith
  , send
  , receive
  , closeInput
  , finish
  ) where

import Control.Concurrent.STM
  ( TBQueue
  , atomically
  , newTBQueueIO
  , readTBQueue
  , unGetTBQueue
  , writeTBQueue
  )
import Data.Aeson (Value)
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Process (Process)
import Infrastructure.Process qualified as Process
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.JsonLine qualified as JsonLine

data Item
  = Message (IO (Either Error Value))
  | Ended Error

data JsonConnection = JsonConnection
  { process :: Process
  , items :: TBQueue Item
  }

closed :: Error
closed = Error.ProtocolViolation "native runtime closed stdout"

decodeLines :: Scope -> Parallel -> LineChannel -> TBQueue Item -> IO ()
decodeLines scope parallel channel items = loop
  where
    put = atomically . writeTBQueue items
    loop = do
      item <- LineChannel.next channel
      case item of
        LineChannel.Line LineChannel.Stdout line
          | JsonLine.isBlank line -> loop
          | otherwise -> do
              pending <- Parallel.decodeLater scope parallel line
              put (Message pending)
              loop
        LineChannel.Line LineChannel.Stderr _ -> loop
        LineChannel.Closed LineChannel.Stderr -> loop
        LineChannel.Closed LineChannel.Stdout -> put (Ended closed)
        LineChannel.Failed failure -> put (Ended failure)

startWith :: Scope -> Int -> Parallel -> Process -> IO JsonConnection
startWith scope maxLineBytes parallel process = do
  channel <- LineChannel.start scope maxLineBytes (const False) process
  items <- newTBQueueIO (fromIntegral LineChannel.capacity)
  Scope.fork scope (decodeLines scope parallel channel items)
  pure JsonConnection {process, items}

start :: Scope -> Parallel -> Process -> IO JsonConnection
start scope = startWith scope JsonLine.maxBytes

send :: JsonConnection -> Value -> IO (Either Error ())
send connection message = Process.write connection.process (JsonLine.encode message)

receive :: JsonConnection -> IO (Either Error Value)
receive connection = do
  item <- atomically $ do
    current <- readTBQueue connection.items
    case current of
      Ended _ -> unGetTBQueue connection.items current
      Message _ -> pure ()
    pure current
  case item of
    Message pending -> pending
    Ended failure -> pure (Left failure)

closeInput :: JsonConnection -> IO ()
closeInput connection = Process.closeStdin connection.process

finish :: JsonConnection -> IO (Either Error ())
finish connection = Process.awaitSuccess connection.process
