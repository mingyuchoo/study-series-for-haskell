{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.OrderLedger
  ( MalformedOrderRow (..)
  , sqliteOrderLedger
  ) where

import Application.Trading.Roles (OrderLedger (..))

import Control.Exception (Exception, throwIO)

import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute, lastInsertRowId, query)
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.SharedKernel (UserId (..))
import Domain.Trading.Order
  ( OrderRecord (..)
  , orderSideText
  , orderStatusText
  , parseOrderSide
  , parseOrderStatus
  )

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

newtype MalformedOrderRow = MalformedOrderRow T.Text
  deriving stock (Show)

instance Exception MalformedOrderRow

data OrderRow = OrderRow
  { rowId :: !Int
  , rowUserId :: !(Maybe Int)
  , rowCode :: !T.Text
  , rowSide :: !T.Text
  , rowLimitPrice :: !Double
  , rowQuantity :: !Int
  , rowEstimatedCost :: !Double
  , rowFee :: !Double
  , rowTotalAmount :: !Double
  , rowStatus :: !T.Text
  , rowCreatedAt :: !T.Text
  }

instance FromRow OrderRow where
  fromRow =
    OrderRow
      <$> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field

sqliteOrderLedger :: DbHandle -> OrderLedger
sqliteOrderLedger db =
  OrderLedger
    { recordOrder = recordOrderIn db
    , recentOrders = recentOrdersIn db
    }

recordFromRow :: OrderRow -> Either T.Text OrderRecord
recordFromRow row = do
  side <- maybe (Left ("unknown side " <> rowSide row)) Right (parseOrderSide (rowSide row))
  status <-
    maybe (Left ("unknown status " <> rowStatus row)) Right (parseOrderStatus (rowStatus row))
  pure
    OrderRecord
      { orderId = Just (rowId row)
      , orderUserId = UserId <$> rowUserId row
      , orderCode = rowCode row
      , orderSide = side
      , orderLimitPrice = rowLimitPrice row
      , orderQuantity = rowQuantity row
      , orderEstimatedCost = rowEstimatedCost row
      , orderFee = rowFee row
      , orderTotalAmount = rowTotalAmount row
      , orderStatus = status
      , orderCreatedAt = rowCreatedAt row
      }

recordOrderIn :: DbHandle -> OrderRecord -> IO OrderRecord
recordOrderIn db record =
  withWriteConnection db $ \conn -> do
    execute
      conn
      "INSERT INTO orders \
      \(user_id, stock_code, side, limit_price, quantity, estimated_cost, fee, total_amount, status, created_at) \
      \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
      ( userIdNumber <$> orderUserId record
      , orderCode record
      , orderSideText (orderSide record)
      , orderLimitPrice record
      , orderQuantity record
      , orderEstimatedCost record
      , orderFee record
      , orderTotalAmount record
      , orderStatusText (orderStatus record)
      , orderCreatedAt record
      )
    newId <- fromIntegral <$> lastInsertRowId conn
    pure record {orderId = Just newId}

recentOrdersIn :: DbHandle -> Maybe UserId -> Int -> IO [OrderRecord]
recentOrdersIn db owner limit =
  withReadConnection db $ \conn -> do
    rows <- case owner of
      Just userId ->
        query conn (selectOrders "WHERE user_id = ?") (userIdNumber userId, limit)
      Nothing ->
        query conn (selectOrders "WHERE user_id IS NULL") (Only limit)
    either (throwIO . MalformedOrderRow) pure (traverse recordFromRow rows)
  where
    selectOrders ownerFilter =
      "SELECT id, user_id, stock_code, side, limit_price, quantity, estimated_cost, fee, \
      \total_amount, status, created_at FROM orders "
        <> ownerFilter
        <> " ORDER BY id DESC LIMIT ?"
