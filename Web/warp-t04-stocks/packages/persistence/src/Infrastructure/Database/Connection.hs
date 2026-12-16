{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , ReadSession (..)
  , closeDatabase
  , initializeDatabase
  , initializeShardDatabase
  , isInMemory
  , queryInSession
  , readerPoolSize
  , tryWithReadSession
  , withReadConnection
  , withReadSession
  , withWriteConnection
  ) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Control.Concurrent.STM
  ( TQueue
  , atomically
  , flushTQueue
  , newTQueueIO
  , readTQueue
  , tryReadTQueue
  , writeTQueue
  )
import Control.Exception (bracket, onException)
import Control.Monad (replicateM, unless)

import Data.Foldable (traverse_)

import Database.SQLite.Simple (Connection, FromRow, Query, SQLData, close, execute_, open)

import Infrastructure.Database.PreparedStatements
  ( PreparedStatements
  , closePreparedStatements
  , newPreparedStatements
  , queryPrepared
  )
import Infrastructure.Database.Schema (createMainSchema, createShardSchema)
import Infrastructure.Database.WalCheckpointer
  ( WalCheckpointer
  , startWalCheckpointer
  , stopWalCheckpointer
  )

data DatabaseSettings = DatabaseSettings
  { databasePath :: !FilePath
  , databaseReaderCount :: !Int
  }
  deriving stock (Eq, Show)

data ReadSession = ReadSession
  { readConnection :: !Connection
  , readStatements :: !PreparedStatements
  }

data DbHandle = DbHandle
  { dbWriter :: !(MVar Connection)
  , dbReaders :: !ReaderPool
  , dbCheckpointer :: !(Maybe WalCheckpointer)
  }

data ReaderPool
  = SharedWithWriter !PreparedStatements
  | ReaderPool !Int !(TQueue ReadSession)

initializeDatabase :: DatabaseSettings -> IO DbHandle
initializeDatabase = openDatabase createMainSchema

initializeShardDatabase :: DatabaseSettings -> IO DbHandle
initializeShardDatabase = openDatabase createShardSchema

openDatabase :: (Connection -> IO ()) -> DatabaseSettings -> IO DbHandle
openDatabase createSchema settings = do
  writer <- open path
  configureConnection writer
  execute_ writer "PRAGMA journal_mode = WAL"
  execute_ writer "PRAGMA cache_size = -32768"
  createSchema writer
  checkpointer <- startCheckpointer writer
  readers <- openReaderPool settings
  DbHandle <$> newMVar writer <*> pure readers <*> pure checkpointer
  where
    path = databasePath settings
    startCheckpointer writer
      | isInMemory path = pure Nothing
      | otherwise = do
          execute_ writer "PRAGMA wal_autocheckpoint = 0"
          Just <$> startWalCheckpointer path

openReaderPool :: DatabaseSettings -> IO ReaderPool
openReaderPool settings
  | isInMemory path = SharedWithWriter <$> newPreparedStatements
  | otherwise = do
      let count = max 1 (databaseReaderCount settings)
      sessions <- replicateM count (openReaderSession path)
      queue <- newTQueueIO
      atomically (traverse_ (writeTQueue queue) sessions)
      pure (ReaderPool count queue)
  where
    path = databasePath settings

openReaderSession :: FilePath -> IO ReadSession
openReaderSession path = do
  conn <- openReader path
  statements <- newPreparedStatements `onException` close conn
  pure ReadSession {readConnection = conn, readStatements = statements}

openReader :: FilePath -> IO Connection
openReader path = do
  conn <- open path
  configureConnection conn
  execute_ conn "PRAGMA cache_size = -16384"
  execute_ conn "PRAGMA query_only = ON"
  unless (isInMemory path) $
    execute_ conn "PRAGMA mmap_size = 268435456"
  pure conn

isInMemory :: FilePath -> Bool
isInMemory path = path == ":memory:" || null path

configureConnection :: Connection -> IO ()
configureConnection conn = do
  execute_ conn "PRAGMA foreign_keys = ON"
  execute_ conn "PRAGMA busy_timeout = 5000"
  execute_ conn "PRAGMA synchronous = NORMAL"
  execute_ conn "PRAGMA temp_store = MEMORY"

closeDatabase :: DbHandle -> IO ()
closeDatabase handle = do
  traverse_ stopWalCheckpointer (dbCheckpointer handle)
  closeReaders handle
  withMVar (dbWriter handle) close

closeReaders :: DbHandle -> IO ()
closeReaders handle =
  case dbReaders handle of
    SharedWithWriter statements ->
      withMVar (dbWriter handle) (const (closePreparedStatements statements))
    ReaderPool _ queue ->
      atomically (flushTQueue queue) >>= traverse_ closeReadSession

closeReadSession :: ReadSession -> IO ()
closeReadSession session = do
  closePreparedStatements (readStatements session)
  close (readConnection session)

readerPoolSize :: DbHandle -> Int
readerPoolSize handle =
  case dbReaders handle of
    SharedWithWriter _ -> 1
    ReaderPool count _ -> count

withWriteConnection :: DbHandle -> (Connection -> IO a) -> IO a
withWriteConnection handle = withMVar (dbWriter handle)

withReadConnection :: DbHandle -> (Connection -> IO a) -> IO a
withReadConnection handle useConnection =
  withReadSession handle (useConnection . readConnection)

withReadSession :: DbHandle -> (ReadSession -> IO a) -> IO a
withReadSession handle useSession =
  case dbReaders handle of
    SharedWithWriter statements ->
      withWriteConnection handle (\conn -> useSession (ReadSession conn statements))
    ReaderPool _ queue -> borrowFrom queue useSession

tryWithReadSession :: DbHandle -> (ReadSession -> IO a) -> IO (Maybe a)
tryWithReadSession handle useSession =
  case dbReaders handle of
    SharedWithWriter _ -> pure Nothing
    ReaderPool _ queue ->
      bracket
        (atomically (tryReadTQueue queue))
        (traverse_ (atomically . writeTQueue queue))
        (traverse useSession)

queryInSession :: (FromRow r) => ReadSession -> Query -> [SQLData] -> IO [r]
queryInSession session =
  queryPrepared (readStatements session) (readConnection session)

borrowFrom :: TQueue a -> (a -> IO b) -> IO b
borrowFrom queue =
  bracket
    (atomically (readTQueue queue))
    (atomically . writeTQueue queue)
