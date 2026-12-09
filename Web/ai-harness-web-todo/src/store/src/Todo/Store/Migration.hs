{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}

module Todo.Store.Migration (
  applySchema,
  configureConnection,
  currentSchemaVersion,
  readSchemaVersion,
  schemaSql,
  schemaStatements,
  withBusyRetry,
) where

import Control.Concurrent (threadDelay)
import Control.Exception (throwIO, try)
import Data.FileEmbed (embedFile, makeRelativeToProject)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Database.SQLite.Simple (
  Connection,
  Error (..),
  Only (..),
  Query (..),
  SQLError (..),
  execute,
  execute_,
  query_,
  withImmediateTransaction,
 )

currentSchemaVersion :: Int
currentSchemaVersion = 1

schemaSql :: Text
schemaSql = TE.decodeUtf8Lenient $(makeRelativeToProject "schema/schema.sql" >>= embedFile)

schemaStatements :: [Query]
schemaStatements =
  map Query
    . filter (not . T.null)
    . map T.strip
    . T.splitOn ";"
    . T.unlines
    . filter (not . T.isPrefixOf "--" . T.stripStart)
    . T.lines
    $ schemaSql

configureConnection :: Connection -> IO ()
configureConnection conn = do
  execute_ conn "PRAGMA busy_timeout = 5000"
  _ <- query_ conn "PRAGMA journal_mode = WAL" :: IO [Only Text]
  execute_ conn "PRAGMA foreign_keys = ON"

applySchema :: Connection -> UTCTime -> IO ()
applySchema conn now = withImmediateTransaction conn $ do
  mapM_ (execute_ conn) schemaStatements
  existing <- readSchemaVersionIn conn
  case existing of
    Just _ -> pure ()
    Nothing ->
      execute
        conn
        "INSERT INTO schema_version (version, applied_at) VALUES (?, ?)"
        (currentSchemaVersion, iso8601Show now)

readSchemaVersion :: Connection -> IO (Maybe Int)
readSchemaVersion = readSchemaVersionIn

readSchemaVersionIn :: Connection -> IO (Maybe Int)
readSchemaVersionIn conn = do
  rows <- query_ conn "SELECT version FROM schema_version ORDER BY version DESC LIMIT 1"
  pure $ case rows of
    Only version : _ -> Just version
    [] -> Nothing

withBusyRetry :: IO a -> IO a
withBusyRetry action = attempt 0 initialDelayMicroseconds
 where
  attempt tries delay = do
    outcome <- try action
    case outcome of
      Right value -> pure value
      Left err
        | tries < maxRetries && isBusy err -> do
            threadDelay delay
            attempt (tries + 1) (min maxDelayMicroseconds (delay * 2))
        | otherwise -> throwIO err

  isBusy :: SQLError -> Bool
  isBusy err = case sqlError err of
    ErrorBusy -> True
    ErrorLocked -> True
    _ -> False

maxRetries :: Int
maxRetries = 10

initialDelayMicroseconds :: Int
initialDelayMicroseconds = 20000

maxDelayMicroseconds :: Int
maxDelayMicroseconds = 500000
