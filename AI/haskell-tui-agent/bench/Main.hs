module Main (main) where

import Chat.ReplyFormat qualified as ReplyFormat
import Control.Concurrent (getNumCapabilities, threadDelay)
import Control.Concurrent.Async (withAsync)
import Control.Exception (evaluate)
import Control.Monad (replicateM, void, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Either (isRight)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Data.Version (showVersion)
import GHC.Clock (getMonotonicTime)
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Scope qualified as Scope
import Presentation.Layout (Layout)
import Presentation.Layout qualified as Layout
import Presentation.Transcript qualified as Transcript
import Protocol.JsonLine qualified as JsonLine
import System.Info (fullCompilerVersion)
import Text.Printf (printf)

milliseconds :: IO a -> IO Double
milliseconds action = do
  started <- getMonotonicTime
  void action
  finished <- getMonotonicTime
  pure ((finished - started) * 1000)

bestOf :: Int -> IO a -> IO Double
bestOf runs action = minimum <$> replicateM runs (milliseconds action)

report :: String -> Double -> Double -> IO ()
report label before after
  | after < 0.01 =
      printf "%-38s %9.2f ms -> %8s     (O(1))\n" label before ("<0.01 ms" :: String)
  | otherwise =
      printf "%-38s %9.2f ms -> %8.2f ms  (x%.1f)\n" label before after (before / after)

measure :: String -> IO Double -> IO Double -> IO ()
measure label before after = do
  earlier <- before
  later <- after
  report label earlier later

paragraph :: Text
paragraph = Text.unwords ["word" <> Text.pack (show index) <> " 세계" | index <- [0 .. 59 :: Int]]

entries :: Int -> [Transcript.Entry]
entries count = map entry [0 .. count - 1]
  where
    entry index
      | even index = Transcript.User paragraph
      | otherwise = Transcript.Assistant Nothing ReplyFormat.Markdown paragraph

deltas :: [Text]
deltas = ["token" <> Text.pack (show index) <> " " | index <- [0 .. 2999 :: Int]]

visible :: [Transcript.Line] -> Int
visible = sum . map (Text.length . Transcript.lineText)

streamFullRewrap :: IO Int
streamFullRewrap = go Text.empty 0 deltas
  where
    go _ total [] = pure total
    go text total (delta : rest) = do
      let grown = text <> delta
      shown <-
        evaluate
          ( visible
              (Transcript.lines [Transcript.Assistant Nothing ReplyFormat.Markdown grown] 120 37)
          )
      go grown (total + shown) rest

streamIncremental :: IO Int
streamIncremental = case deltas of
  [] -> pure 0
  first : rest ->
    go
      (Layout.push (Layout.empty 120) (Transcript.Assistant Nothing ReplyFormat.Markdown first))
      0
      rest
  where
    go _ total [] = pure total
    go layout total (delta : rest) = do
      let grown = fromMaybe layout (Layout.extendAssistant layout delta)
      shown <- evaluate (visible (Layout.window grown 37 0))
      go grown (total + shown) rest

relayout :: Layout.Map -> Layout -> IORef Int -> IO Int
relayout strategy layout width = evaluate . Layout.total . Layout.resize strategy layout =<< readIORef width

countLines :: [Transcript.Entry] -> IORef Int -> IO Int
countLines history width = evaluate . Transcript.count history =<< readIORef width

bigLine :: Int -> ByteString
bigLine bytes =
  "{\"type\":\"user\",\"message\":{\"content\":["
    <> ByteString.intercalate "," (replicate (bytes `div` ByteString.length item) item)
    <> "]}}"
  where
    item = "{\"type\":\"tool_result\",\"content\":\"" <> Char8.replicate 200 'x' <> "\"}"

decodeAll :: Parallel -> [ByteString] -> IO ()
decodeAll parallel encoded = Scope.with $ \scope -> do
  pending <- traverse (Parallel.decodeLater scope parallel) encoded
  mapM_ (>>= evaluate) pending

tick :: IORef Double -> IORef Bool -> IO ()
tick longest running = do
  continue <- readIORef running
  when continue $ do
    gap <- milliseconds (threadDelay 1000)
    modifyIORef' longest (max gap)
    tick longest running

longestStall :: IO () -> IO Double
longestStall work = do
  longest <- newIORef 0
  running <- newIORef True
  withAsync (tick longest running) $ \_ -> do
    threadDelay 20000
    work
    threadDelay 20000
    writeIORef running False
  readIORef longest

main :: IO ()
main = do
  workers <- Parallel.defaultWorkerCount
  capabilities <- getNumCapabilities
  let pool = Parallel.create Parallel.offloadThreshold workers
      history = entries 2000
      layout = Layout.ofEntries Layout.sequential 120 history
      lines_ = replicate 16 (bigLine (4 * 1024 * 1024))
      line = bigLine (8 * 1024 * 1024)
  Text.putStrLn . Text.pack $
    "GHC "
      <> showVersion fullCompilerVersion
      <> ", "
      <> show workers
      <> " workers, "
      <> show capabilities
      <> " capabilities\n"
  _ <- evaluate (Layout.total layout)
  wide <- newIORef 120
  narrow <- newIORef 80
  _ <- evaluate (sum (map ByteString.length (line : lines_)))
  measure
    "scroll limit, 2000 entries"
    (bestOf 3 (countLines history wide))
    (bestOf 3 (evaluate (Layout.total layout)))
  measure
    "stream 3000 deltas + window"
    (bestOf 1 streamFullRewrap)
    (bestOf 3 streamIncremental)
  measure
    "resize relayout, 2000 entries"
    (bestOf 3 (relayout Layout.sequential layout narrow))
    (bestOf 3 (relayout (Layout.Map (Parallel.map pool)) layout narrow))
  measure
    "decode 16 x 4 MiB lines"
    (bestOf 3 (decodeAll Parallel.sequential lines_))
    (bestOf 3 (decodeAll pool lines_))
  valid <- evaluate (isRight (JsonLine.decode line))
  let stall
        | valid =
            measure
              "UI stall while decoding 8 MiB"
              (longestStall (decodeAll Parallel.sequential [line]))
              (longestStall (decodeAll pool [line]))
        | otherwise = Text.putStrLn "the 8 MiB line did not decode"
  stall
