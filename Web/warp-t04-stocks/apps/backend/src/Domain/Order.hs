{-# LANGUAGE OverloadedStrings #-}

module Domain.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , computeFee
  , orderSideText
  , parseOrderSide
  , validateAndBuildOrder
  ) where

import Data.Text qualified as T

import Domain.MarketTypes (StockSpec (..), stockListing)

data OrderSide
  = Buy
  | Sell
  deriving (Eq, Show)

orderSideText :: OrderSide -> T.Text
orderSideText Buy = "buy"
orderSideText Sell = "sell"

parseOrderSide :: T.Text -> Maybe OrderSide
parseOrderSide raw =
  case T.toLower (T.strip raw) of
    "buy" -> Just Buy
    "sell" -> Just Sell
    _ -> Nothing

data OrderRequest = OrderRequest
  { orderReqCode :: !T.Text
  , orderReqSide :: !OrderSide
  , orderReqLimitPrice :: !Double
  , orderReqQuantity :: !Int
  }
  deriving (Eq, Show)

data OrderRecord = OrderRecord
  { orderId :: !(Maybe Int)
  , orderUserId :: !(Maybe Int)
  , orderCode :: !T.Text
  , orderSide :: !OrderSide
  , orderLimitPrice :: !Double
  , orderQuantity :: !Int
  , orderEstimatedCost :: !Double
  , orderFee :: !Double
  , orderTotalAmount :: !Double
  , orderStatus :: !T.Text
  , orderCreatedAt :: !T.Text
  }
  deriving (Eq, Show)

data OrderError
  = UnknownStockCode
  | InvalidLimitPrice
  | InvalidQuantity
  deriving (Eq, Show)

computeFee :: Double -> Double
computeFee cost = max 1.0 (cost * 0.0003)

validateAndBuildOrder
  :: Maybe Int
  -> T.Text
  -> OrderRequest
  -> Either OrderError OrderRecord
validateAndBuildOrder mUid createdAt req
  | not knownCode = Left UnknownStockCode
  | orderReqLimitPrice req <= 0 = Left InvalidLimitPrice
  | orderReqQuantity req <= 0 || orderReqQuantity req > 1000000 = Left InvalidQuantity
  | otherwise =
      let cost = orderReqLimitPrice req * fromIntegral (orderReqQuantity req)
          fee = computeFee cost
          total =
            case orderReqSide req of
              Buy -> cost + fee
              Sell -> max 0.0 (cost - fee)
       in Right
            OrderRecord
              { orderId = Nothing
              , orderUserId = mUid
              , orderCode = normalizedCode
              , orderSide = orderReqSide req
              , orderLimitPrice = orderReqLimitPrice req
              , orderQuantity = orderReqQuantity req
              , orderEstimatedCost = cost
              , orderFee = fee
              , orderTotalAmount = total
              , orderStatus = "filled"
              , orderCreatedAt = createdAt
              }
  where
    normalizedCode = T.toUpper (T.strip (orderReqCode req))
    knownCode = any (\spec -> specCode spec == normalizedCode) stockListing
