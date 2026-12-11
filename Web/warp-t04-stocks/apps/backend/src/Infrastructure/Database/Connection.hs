{-# LANGUAGE OverloadedStrings #-}

module Infrastructure.Database.Connection
  ( DbHandle
  , closeDatabase
  , initializeDatabase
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

import Infrastructure.Config.AppConfig (AppConfig (..))
import Infrastructure.Database.Schema (createSchema)

data DbHandle = DbHandle
  { dbWriter :: !(MVar Connection)
  , dbReaders :: !ReaderPool
  }

data ReaderPool
  = SharedWithWriter
  | ReaderPool !(TQueue Connection)

initializeDatabase :: AppConfig -> IO DbHandle
initializeDatabase cfg = do
  writer <- open (dbPath cfg)
  configureConnection writer
  execute_ writer "PRAGMA journal_mode = WAL"
  createSchema writer
  readers <- openReaderPool cfg
  DbHandle <$> newMVar writer <*> pure readers

openReaderPool :: AppConfig -> IO ReaderPool
openReaderPool cfg
  | isInMemory (dbPath cfg) = pure SharedWithWriter
  | otherwise = do
      connections <- replicateM (max 1 (dbReaderCount cfg)) (openReader (dbPath cfg))
      queue <- newTQueueIO
      atomically (traverse_ (writeTQueue queue) connections)
      pure (ReaderPool queue)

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
