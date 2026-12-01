module Infrastructure.LineChannel
  ( Stream (..)
  , Item (..)
  , LineChannel
  , start
  , next
  , capacity
  ) where

import Control.Concurrent.STM
  ( TBQueue
  , atomically
  , newTBQueueIO
  , readTBQueue
  , writeTBQueue
  )
import Control.Exception (IOException, try)
import Control.Monad (when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Text qualified as Text
import Infrastructure.Process (Process)
import Infrastructure.Process qualified as Process
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.IO (Handle)

data Stream = Stdout | Stderr
  deriving stock (Eq, Show)

data Item
  = Line Stream ByteString
  | Closed Stream
  | Failed Error
  deriving stock (Eq, Show)

newtype LineChannel = LineChannel (TBQueue Item)

capacity :: Int
capacity = 64

chunkBytes :: Int
chunkBytes = 64 * 1024

oversized :: Int -> Error
oversized maxLineBytes =
  Error.ProtocolViolation
    ("native runtime line exceeds " <> Text.pack (show maxLineBytes) <> " bytes")

withoutCarriageReturn :: ByteString -> ByteString
withoutCarriageReturn line = case Char8.unsnoc line of
  Just (rest, '\r') -> rest
  _ -> line

readLines :: Int -> (ByteString -> Bool) -> Stream -> Handle -> TBQueue Item -> IO ()
readLines maxLineBytes keep stream source items = fill [] 0
  where
    put = atomically . writeTBQueue items
    deliver line = when (keep line) (put (Line stream line))
    assemble held = withoutCarriageReturn (ByteString.concat (reverse held))
    fill held size = do
      chunk <- try (ByteString.hGetSome source chunkBytes)
      case chunk of
        Left (_ :: IOException) -> put (Closed stream)
        Right bytes
          | ByteString.null bytes -> do
              when (size > 0) (deliver (assemble held))
              put (Closed stream)
          | otherwise -> consume held size bytes
    consume held size bytes = case Char8.elemIndex '\n' bytes of
      Nothing
        | size + ByteString.length bytes > maxLineBytes -> put (Failed (oversized maxLineBytes))
        | otherwise -> fill (bytes : held) (size + ByteString.length bytes)
      Just index
        | size + index > maxLineBytes -> put (Failed (oversized maxLineBytes))
        | otherwise -> do
            deliver (assemble (ByteString.take index bytes : held))
            consume [] 0 (ByteString.drop (index + 1) bytes)

start :: Scope -> Int -> (ByteString -> Bool) -> Process -> IO LineChannel
start scope maxLineBytes keepStderr process = do
  items <- newTBQueueIO (fromIntegral capacity)
  Scope.fork
    scope
    (readLines maxLineBytes (const True) Stdout (Process.stdout process) items)
  Scope.fork scope (readLines maxLineBytes keepStderr Stderr (Process.stderr process) items)
  pure (LineChannel items)

next :: LineChannel -> IO Item
next (LineChannel items) = atomically (readTBQueue items)
