{-# LANGUAGE OverloadedStrings #-}

module Application.TradingContextSpec
  ( spec
  ) where

import Application.Clock (Clock (..))
import Application.Trading.OrderDesk
  ( OrderDeskRoles (..)
  , OrderService (..)
  , mkOrderService
  )
import Application.Trading.Roles (OrderLedger (..))

import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)

import Domain.SharedKernel (UserId (..))
import Domain.Trading.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , OrderStatus (..)
  )

import Test.Hspec

inMemoryLedger :: IORef [OrderRecord] -> OrderLedger
inMemoryLedger records =
  OrderLedger
    { recordOrder = \record ->
        atomicModifyIORef' records $ \existing ->
          let saved = record {orderId = Just (length existing + 1)}
           in (saved : existing, saved)
    , recentOrders = \owner limit ->
        take limit . filter ((== owner) . orderUserId) <$> readIORef records
    }

spec :: Spec
spec = describe "Order desk context (fake roles)" $ do
  it "fills, timestamps, and records a valid order" $ do
    records <- newIORef []
    let desk =
          mkOrderService
            (OrderDeskRoles (inMemoryLedger records) (Clock (pure "2026-12-12T09:30:00Z")))
    outcome <- placeOrder desk (Just (UserId 3)) (OrderRequest "lumo" Sell 236.4 10)
    case outcome of
      Left err -> expectationFailure (show err)
      Right record -> do
        orderId record `shouldBe` Just 1
        orderCode record `shouldBe` "LUMO"
        orderStatus record `shouldBe` Filled
        orderCreatedAt record `shouldBe` "2026-12-12T09:30:00Z"
    map orderId <$> listOrders desk (Just (UserId 3)) `shouldReturn` [Just 1]
    listOrders desk Nothing `shouldReturn` []

  it "rejects an invalid order without recording it" $ do
    records <- newIORef []
    let desk = mkOrderService (OrderDeskRoles (inMemoryLedger records) (Clock (pure "t")))
    placeOrder desk Nothing (OrderRequest "ORBX" Buy (-1) 10)
      `shouldReturn` Left InvalidLimitPrice
    readIORef records `shouldReturn` []
