{-# LANGUAGE OverloadedStrings #-}

module Domain.TradingSpec
  ( spec
  ) where

import Domain.SharedKernel (UserId (..))
import Domain.Trading.Order
  ( Order (..)
  , OrderError (..)
  , OrderEvent (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , OrderStatus (..)
  , PricedOrder (..)
  , advanceOrder
  , computeFee
  , orderSideText
  , orderStatusText
  , parseOrderSide
  , parseOrderStatus
  , submitOrder
  )

import Test.Hspec

closeTo :: Double -> Double -> Bool
closeTo expected actual = abs (expected - actual) < 1e-9

spec :: Spec
spec = describe "Domain.Trading.Order" $ do
  it "computes fee with a $1 minimum" $ do
    computeFee 1000.0 `shouldBe` 1.0
    computeFee 100000.0 `shouldSatisfy` closeTo 30.0

  it "prices a valid buy order and waits for execution" $
    case submitOrder (Just (UserId 1)) (OrderRequest " orbx " Buy 50.0 500) of
      PendingExecution priced -> do
        pricedCode priced `shouldBe` "ORBX"
        pricedCost priced `shouldBe` 25000.0
        pricedFee priced `shouldSatisfy` closeTo 7.5
        pricedTotal priced `shouldSatisfy` closeTo 25007.5
      other -> expectationFailure ("expected a pending order, got " <> show other)

  it "deducts the fee from a sell order without going negative" $
    case submitOrder Nothing (OrderRequest "FLKS" Sell 0.001 100) of
      PendingExecution priced -> pricedTotal priced `shouldBe` 0.0
      other -> expectationFailure ("expected a pending order, got " <> show other)

  it "fills a pending order at the execution time" $ do
    let submitted = submitOrder (Just (UserId 7)) (OrderRequest "ORBX" Buy 50.0 500)
    case advanceOrder submitted (FilledAt "2026-12-11T00:00:00Z") of
      Executed record -> do
        orderId record `shouldBe` Nothing
        orderUserId record `shouldBe` Just (UserId 7)
        orderStatus record `shouldBe` Filled
        orderCreatedAt record `shouldBe` "2026-12-11T00:00:00Z"
        orderTotalAmount record `shouldSatisfy` closeTo 25007.5
      other -> expectationFailure ("expected an executed order, got " <> show other)

  it "rejects unknown symbols and out-of-range inputs" $ do
    submitOrder Nothing (OrderRequest "NOPE" Buy 10.0 100)
      `shouldBe` Rejected UnknownStockCode
    submitOrder Nothing (OrderRequest "ORBX" Buy 0.0 100)
      `shouldBe` Rejected InvalidLimitPrice
    submitOrder Nothing (OrderRequest "ORBX" Buy 10.0 0) `shouldBe` Rejected InvalidQuantity
    submitOrder Nothing (OrderRequest "ORBX" Buy 10.0 1000001)
      `shouldBe` Rejected InvalidQuantity

  it "keeps settled orders unchanged" $ do
    advanceOrder (Rejected InvalidQuantity) (FilledAt "t") `shouldBe` Rejected InvalidQuantity
    let executed = advanceOrder (submitOrder Nothing (OrderRequest "ORBX" Buy 1.0 1)) (FilledAt "t")
    advanceOrder executed (FilledAt "later") `shouldBe` executed

  it "round-trips sides and statuses through their text form" $ do
    map (parseOrderSide . orderSideText) [Buy, Sell] `shouldBe` [Just Buy, Just Sell]
    parseOrderSide " SELL " `shouldBe` Just Sell
    parseOrderSide "hold" `shouldBe` Nothing
    parseOrderStatus (orderStatusText Filled) `shouldBe` Just Filled
