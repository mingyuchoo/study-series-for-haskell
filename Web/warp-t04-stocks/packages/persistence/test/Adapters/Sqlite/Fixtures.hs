{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.Fixtures
  ( fixedClock
  , insertUser
  , withArchive
  , withDatabase
  ) where

import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)

import Application.Clock (Clock (..))
import Application.Market.Roles (MarketArchive)

import Control.Exception (bracket)

import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute, lastInsertRowId)

import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , closeDatabase
  , initializeDatabase
  , withWriteConnection
  )
import Infrastructure.Database.GroupCommitWriter (withGroupCommitWriter)

fixedClock :: Clock
fixedClock = Clock (pure "2026-12-12T00:00:00Z")

withDatabase :: (DbHandle -> IO a) -> IO a
withDatabase =
  bracket (initializeDatabase (DatabaseSettings ":memory:" 1)) closeDatabase

withArchive :: (DbHandle -> MarketArchive -> IO a) -> IO a
withArchive action =
  withDatabase $ \db ->
    withGroupCommitWriter db 64 $ \writer ->
      action db (sqliteMarketArchive db writer fixedClock)

insertUser :: DbHandle -> T.Text -> IO UserId
insertUser db name =
  withWriteConnection db $ \conn -> do
    execute conn "INSERT INTO users (name) VALUES (?)" (Only name)
    UserId . fromIntegral <$> lastInsertRowId conn
