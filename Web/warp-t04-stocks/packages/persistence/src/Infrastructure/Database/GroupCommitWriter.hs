module Infrastructure.Database.GroupCommitWriter
  ( GroupCommitWriter
  , WriterStopped (..)
  , submitWrite
  , withGroupCommitWriter
  ) where

import Control.Concurrent (forkIO, killThread)
import Control.Concurrent.STM
  ( TBQueue
  , atomically
  , flushTBQueue
  , newEmptyTMVarIO
  , newTBQueueIO
  , readTBQueue
  , readTMVar
  , tryPutTMVar
  , writeTBQueue
  )
import Control.Exception
  ( Exception (..)
  , SomeException
  , bracket
  , finally
  , onException
  , throwIO
  )
import Control.Monad (forever, void)

import Data.Foldable (traverse_)

import Database.SQLite.Simple (Connection, withTransaction)

import Infrastructure.Concurrent (trySync)
import Infrastructure.Database.Connection (DbHandle, withWriteConnection)

import Numeric.Natural (Natural)

data WriteRequest = WriteRequest
  { requestRun :: Connection -> IO (IO ())
  , requestFail :: SomeException -> IO ()
  }

newtype GroupCommitWriter = GroupCommitWriter (TBQueue WriteRequest)

data WriterStopped = WriterStopped
  deriving stock (Show)

instance Exception WriterStopped

withGroupCommitWriter :: DbHandle -> Natural -> (GroupCommitWriter -> IO a) -> IO a
withGroupCommitWriter db capacity useWriter = do
  queue <- newTBQueueIO capacity
  bracket
    (forkIO (writerLoop db queue))
    killThread
    (const (useWriter (GroupCommitWriter queue)))

submitWrite :: GroupCommitWriter -> (Connection -> IO a) -> IO a
submitWrite (GroupCommitWriter queue) action = do
  outcome <- newEmptyTMVarIO
  let deliver result = void (atomically (tryPutTMVar outcome result))
      request =
        WriteRequest
          { requestRun = fmap (deliver . Right) . action
          , requestFail = deliver . Left
          }
  atomically (writeTBQueue queue request)
  atomically (readTMVar outcome) >>= either throwIO pure

writerLoop :: DbHandle -> TBQueue WriteRequest -> IO ()
writerLoop db queue =
  forever commitNextGroup `finally` failPending
  where
    commitNextGroup = do
      group <- atomically ((:) <$> readTBQueue queue <*> flushTBQueue queue)
      commitGroup db group `onException` failAll group
    failPending = atomically (flushTBQueue queue) >>= failAll
    failAll = traverse_ (`requestFail` toException WriterStopped)

commitGroup :: DbHandle -> [WriteRequest] -> IO ()
commitGroup db group = do
  outcome <- trySync (inTransaction db (\conn -> traverse (`requestRun` conn) group))
  case outcome of
    Right confirmations -> sequence_ confirmations
    Left _ -> traverse_ (commitAlone db) group

commitAlone :: DbHandle -> WriteRequest -> IO ()
commitAlone db request = do
  outcome <- trySync (inTransaction db (requestRun request))
  either (requestFail request) id outcome

inTransaction :: DbHandle -> (Connection -> IO a) -> IO a
inTransaction db action =
  withWriteConnection db (\conn -> withTransaction conn (action conn))
