{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.WalCheckpointer
  ( WalCheckpointer
  , startWalCheckpointer
  , stopWalCheckpointer
  ) where

import Control.Concurrent (ThreadId, forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (MVar, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (finally)
import Control.Monad (forever, when)

import Database.SQLite.Simple (Connection, Query, close, execute_, open, query_)

import Infrastructure.Concurrent (trySync)

import System.IO (hPutStrLn, stderr)

data WalCheckpointer = WalCheckpointer
  { checkpointerThread :: !ThreadId
  , checkpointerStopped :: !(MVar ())
  }

data CheckpointResult = CheckpointResult
  { resultBusy :: !Int
  , resultLogFrames :: !Int
  }

checkpointIntervalMicros :: Int
checkpointIntervalMicros = 100000

restartThresholdFrames :: Int
restartThresholdFrames = 8192

startWalCheckpointer :: FilePath -> IO WalCheckpointer
startWalCheckpointer path = do
  conn <- open path
  execute_ conn "PRAGMA busy_timeout = 5000"
  execute_ conn "PRAGMA journal_size_limit = 67108864"
  stopped <- newEmptyMVar
  thread <-
    forkIO (forever (checkpointOnce conn) `finally` (close conn >> putMVar stopped ()))
  pure WalCheckpointer {checkpointerThread = thread, checkpointerStopped = stopped}

stopWalCheckpointer :: WalCheckpointer -> IO ()
stopWalCheckpointer checkpointer = do
  killThread (checkpointerThread checkpointer)
  takeMVar (checkpointerStopped checkpointer)

checkpointOnce :: Connection -> IO ()
checkpointOnce conn = do
  threadDelay checkpointIntervalMicros
  outcome <- trySync (checkpointWith conn "PRAGMA wal_checkpoint(PASSIVE)")
  case outcome of
    Left err -> reportFailure err
    Right result ->
      when (needsRestart result) $
        trySync (checkpointWith conn "PRAGMA wal_checkpoint(RESTART)")
          >>= either reportFailure (const (pure ()))
  where
    reportFailure err = hPutStrLn stderr ("wal checkpoint failed: " <> show err)

needsRestart :: CheckpointResult -> Bool
needsRestart result =
  resultBusy result == 0 && resultLogFrames result >= restartThresholdFrames

checkpointWith :: Connection -> Query -> IO CheckpointResult
checkpointWith conn pragma = do
  rows <- query_ conn pragma
  case rows of
    [(busy, logFrames, _ :: Int)] -> pure (CheckpointResult busy logFrames)
    _ -> fail ("unexpected result for " <> show pragma)
