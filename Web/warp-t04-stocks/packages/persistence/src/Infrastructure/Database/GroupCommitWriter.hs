module Infrastructure.Database.GroupCommitWriter
  ( GroupCommitWriter
  , WriteSession (..)
  , WriterStopped (..)
  , executeInSession
  , submitWrite
  , withGroupCommitWriter
  ) where

import Control.Concurrent (forkIO, killThread)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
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

import Database.SQLite.Simple (Connection, Query, SQLData, withTransaction)

import Infrastructure.Concurrent (trySync)
import Infrastructure.Database.Connection (DbHandle, withWriteConnection)
import Infrastructure.Database.PreparedStatements
  ( PreparedStatements
  , closePreparedStatements
  , executePrepared
  , newPreparedStatements
  )

import Numeric.Natural (Natural)

data WriteSession = WriteSession
  { sessionConnection :: !Connection
  , sessionStatements :: !PreparedStatements
  }

data WriteRequest = WriteRequest
  { requestRun :: WriteSession -> IO (IO ())
  , requestFail :: SomeException -> IO ()
  }

newtype GroupCommitWriter = GroupCommitWriter (TBQueue WriteRequest)

data WriterStopped = WriterStopped
  deriving stock (Show)

instance Exception WriterStopped

withGroupCommitWriter :: DbHandle -> Natural -> (GroupCommitWriter -> IO a) -> IO a
withGroupCommitWriter db capacity useWriter = do
  queue <- newTBQueueIO capacity
  bracket (startWriter db queue) stopWriter (const (useWriter (GroupCommitWriter queue)))
  where
    startWriter handle queue = do
      stopped <- newEmptyMVar
      thread <- forkIO (writerLoop handle queue `finally` putMVar stopped ())
      pure (thread, stopped)
    stopWriter (thread, stopped) = killThread thread >> takeMVar stopped

submitWrite :: GroupCommitWriter -> (WriteSession -> IO a) -> IO a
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

executeInSession :: WriteSession -> Query -> [[SQLData]] -> IO ()
executeInSession session =
  executePrepared (sessionStatements session) (sessionConnection session)

writerLoop :: DbHandle -> TBQueue WriteRequest -> IO ()
writerLoop db queue = do
  statements <- newPreparedStatements
  forever (commitNextGroup statements)
    `finally` failPending
    `finally` withWriteConnection db (const (closePreparedStatements statements))
  where
    commitNextGroup statements = do
      group <- atomically ((:) <$> readTBQueue queue <*> flushTBQueue queue)
      commitGroup db statements group `onException` failAll group
    failPending = atomically (flushTBQueue queue) >>= failAll
    failAll = traverse_ (`requestFail` toException WriterStopped)

commitGroup :: DbHandle -> PreparedStatements -> [WriteRequest] -> IO ()
commitGroup db statements group = do
  outcome <-
    trySync (inTransaction db statements (\session -> traverse (`requestRun` session) group))
  case outcome of
    Right confirmations -> sequence_ confirmations
    Left _ -> traverse_ (commitAlone db statements) group

commitAlone :: DbHandle -> PreparedStatements -> WriteRequest -> IO ()
commitAlone db statements request = do
  outcome <- trySync (inTransaction db statements (requestRun request))
  either (requestFail request) id outcome

inTransaction :: DbHandle -> PreparedStatements -> (WriteSession -> IO a) -> IO a
inTransaction db statements action =
  withWriteConnection db $ \conn ->
    withTransaction conn (action (WriteSession conn statements))
