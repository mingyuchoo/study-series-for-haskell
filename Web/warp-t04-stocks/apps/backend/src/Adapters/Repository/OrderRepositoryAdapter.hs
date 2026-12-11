{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module Adapters.Repository.OrderRepositoryAdapter
  ( mkOrderRepositoryPort
  ) where

import Application.Ports (OrderRepositoryPort (..))

import Data.Maybe (fromMaybe)
import Data.Text qualified as T

import Database.SQLite.Simple (Only (..), execute, query)
import Database.SQLite.Simple.FromRow (FromRow (..), field)

import Domain.Order (OrderRecord (..), OrderSide (Buy), orderSideText, parseOrderSide)

import Infrastructure.Database.Connection
  ( DbHandle
  , withReadConnection
  , withWriteConnection
  )

data OrderRow = OrderRow
  { oRowId :: !Int
  , oRowUserId :: !(Maybe Int)
  , oRowCode :: !T.Text
  , oRowSide :: !T.Text
  , oRowLimitPrice :: !Double
  , oRowQuantity :: !Int
  , oRowEstimatedCost :: !Double
  , oRowFee :: !Double
  , oRowTotalAmount :: !Double
  , oRowStatus :: !T.Text
  , oRowCreatedAt :: !T.Text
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

toDomain :: OrderRow -> OrderRecord
toDomain OrderRow {..} =
  OrderRecord
    { orderId = Just oRowId
    , orderUserId = oRowUserId
    , orderCode = oRowCode
    , orderSide = fromMaybe Buy (parseOrderSide oRowSide)
    , orderLimitPrice = oRowLimitPrice
    , orderQuantity = oRowQuantity
    , orderEstimatedCost = oRowEstimatedCost
    , orderFee = oRowFee
    , orderTotalAmount = oRowTotalAmount
    , orderStatus = oRowStatus
    , orderCreatedAt = oRowCreatedAt
    }

mkOrderRepositoryPort :: DbHandle -> OrderRepositoryPort
mkOrderRepositoryPort db =
  OrderRepositoryPort
    { repoInsertOrder = insertOrder db
    , repoListOrders = listOrders db
    }

insertOrder :: DbHandle -> OrderRecord -> IO OrderRecord
insertOrder db rec =
  withWriteConnection db $ \conn -> do
    execute
      conn
      "INSERT INTO orders \
      \(user_id, stock_code, side, limit_price, quantity, estimated_cost, fee, total_amount, status, created_at) \
      \VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
      ( orderUserId rec
      , orderCode rec
      , orderSideText (orderSide rec)
      , orderLimitPrice rec
      , orderQuantity rec
      , orderEstimatedCost rec
      , orderFee rec
      , orderTotalAmount rec
      , orderStatus rec
      , orderCreatedAt rec
      )
    rows <- query conn "SELECT last_insert_rowid()" () :: IO [Only Integer]
    let newId = case rows of
          [Only n] -> fromIntegral n :: Int
          _ -> 0
    pure rec {orderId = Just newId}

listOrders :: DbHandle -> Maybe Int -> Int -> IO [OrderRecord]
listOrders db mUid limitN =
  withReadConnection db $ \conn -> do
    rows <-
      case mUid of
        Just uid ->
          query
            conn
            "SELECT id, user_id, stock_code, side, limit_price, quantity, estimated_cost, fee, total_amount, status, created_at \
            \FROM orders \
            \WHERE user_id = ? \
            \ORDER BY id DESC \
            \LIMIT ?"
            (uid, limitN)
            :: IO [OrderRow]
        Nothing ->
          query
            conn
            "SELECT id, user_id, stock_code, side, limit_price, quantity, estimated_cost, fee, total_amount, status, created_at \
            \FROM orders \
            \WHERE user_id IS NULL \
            \ORDER BY id DESC \
            \LIMIT ?"
            (Only limitN)
            :: IO [OrderRow]
    pure (map toDomain rows)
