{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , closeDatabase
  , initializeDatabase
  , initializeShardDatabase
  , isInMemory
  , withReadConnection
  , withWriteConnection
  ) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Control.Concurrent.STM
  ( TQueue
  , atomically
  , flushTQueue
  , newTQueueIO
  , readTQueue
  , writeTQueue
  )
import Control.Exception (bracket)
import Control.Monad (replicateM)

import Data.Foldable (traverse_)

import Database.SQLite.Simple (Connection, close, execute_, open)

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

data DbHandle = DbHandle
  { dbWriter :: !(MVar Connection)
  , dbReaders :: !ReaderPool
  , dbCheckpointer :: !(Maybe WalCheckpointer)
  }

data ReaderPool
  = SharedWithWriter
  | ReaderPool !(TQueue Connection)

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
  | isInMemory path = pure SharedWithWriter
  | otherwise = do
      connections <- replicateM (max 1 (databaseReaderCount settings)) (openReader path)
      queue <- newTQueueIO
      atomically (traverse_ (writeTQueue queue) connections)
      pure (ReaderPool queue)
  where
    path = databasePath settings

openReader :: FilePath -> IO Connection
openReader path = do
  conn <- open path
  configureConnection conn
  execute_ conn "PRAGMA query_only = ON"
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
  closeReaders (dbReaders handle)
  withMVar (dbWriter handle) close

closeReaders :: ReaderPool -> IO ()
closeReaders SharedWithWriter = pure ()
closeReaders (ReaderPool queue) =
  atomically (flushTQueue queue) >>= traverse_ close

withWriteConnection :: DbHandle -> (Connection -> IO a) -> IO a
withWriteConnection handle = withMVar (dbWriter handle)

withReadConnection :: DbHandle -> (Connection -> IO a) -> IO a
withReadConnection handle useConnection =
  case dbReaders handle of
    SharedWithWriter -> withWriteConnection handle useConnection
    ReaderPool queue -> borrowFrom queue useConnection

borrowFrom :: TQueue Connection -> (Connection -> IO a) -> IO a
borrowFrom queue =
  bracket
    (atomically (readTQueue queue))
    (atomically . writeTQueue queue)
