module Infrastructure.Database.PreparedStatements
  ( PreparedStatements
  , closePreparedStatements
  , executePrepared
  , newPreparedStatements
  ) where

import Data.Foldable (traverse_)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T

import Database.SQLite.Simple
  ( Connection
  , Query (..)
  , SQLData
  , Statement
  , bind
  , closeStatement
  , nextRow
  , openStatement
  , reset
  )

newtype PreparedStatements = PreparedStatements (IORef (Map.Map T.Text Statement))

newPreparedStatements :: IO PreparedStatements
newPreparedStatements = PreparedStatements <$> newIORef Map.empty

closePreparedStatements :: PreparedStatements -> IO ()
closePreparedStatements (PreparedStatements cache) = do
  statements <- atomicModifyIORef' cache (\held -> (Map.empty, Map.elems held))
  traverse_ closeStatement statements

executePrepared :: PreparedStatements -> Connection -> Query -> [[SQLData]] -> IO ()
executePrepared _ _ _ [] = pure ()
executePrepared statements conn sql rows = do
  statement <- preparedFor statements conn sql
  traverse_ (stepWith statement) rows

preparedFor :: PreparedStatements -> Connection -> Query -> IO Statement
preparedFor (PreparedStatements cache) conn sql = do
  held <- readIORef cache
  case Map.lookup (fromQuery sql) held of
    Just statement -> pure statement
    Nothing -> do
      statement <- openStatement conn sql
      modifyIORef' cache (Map.insert (fromQuery sql) statement)
      pure statement

stepWith :: Statement -> [SQLData] -> IO ()
stepWith statement row = do
  reset statement
  bind statement row
  drain
  where
    drain = do
      next <- nextRow statement :: IO (Maybe [SQLData])
      maybe (pure ()) (const drain) next
