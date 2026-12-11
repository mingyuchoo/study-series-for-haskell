{-# LANGUAGE OverloadedStrings #-}

module Domain.Trading.Order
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
  ) where

import Data.Text qualified as T

import Domain.Market.Types (StockSpec (..), stockListing)
import Domain.SharedKernel (UserId)

data OrderSide
  = Buy
  | Sell
  deriving stock (Eq, Show, Enum, Bounded)

data OrderStatus
  = Filled
  deriving stock (Eq, Show, Enum, Bounded)

data OrderRequest = OrderRequest
  { orderReqCode :: !T.Text
  , orderReqSide :: !OrderSide
  , orderReqLimitPrice :: !Double
  , orderReqQuantity :: !Int
  }
  deriving stock (Eq, Show)

data PricedOrder = PricedOrder
  { pricedOwner :: !(Maybe UserId)
  , pricedCode :: !T.Text
  , pricedSide :: !OrderSide
  , pricedLimitPrice :: !Double
  , pricedQuantity :: !Int
  , pricedCost :: !Double
  , pricedFee :: !Double
  , pricedTotal :: !Double
  }
  deriving stock (Eq, Show)

data OrderRecord = OrderRecord
  { orderId :: !(Maybe Int)
  , orderUserId :: !(Maybe UserId)
  , orderCode :: !T.Text
  , orderSide :: !OrderSide
  , orderLimitPrice :: !Double
  , orderQuantity :: !Int
  , orderEstimatedCost :: !Double
  , orderFee :: !Double
  , orderTotalAmount :: !Double
  , orderStatus :: !OrderStatus
  , orderCreatedAt :: !T.Text
  }
  deriving stock (Eq, Show)

data OrderError
  = UnknownStockCode
  | InvalidLimitPrice
  | InvalidQuantity
  deriving stock (Eq, Show)

data Order
  = PendingExecution !PricedOrder
  | Executed !OrderRecord
  | Rejected !OrderError
  deriving stock (Eq, Show)

newtype OrderEvent
  = FilledAt T.Text
  deriving stock (Eq, Show)

maximumQuantity :: Int
maximumQuantity = 1000000

orderSideText :: OrderSide -> T.Text
orderSideText Buy = "buy"
orderSideText Sell = "sell"

parseOrderSide :: T.Text -> Maybe OrderSide
parseOrderSide raw = lookup (T.toLower (T.strip raw)) [(orderSideText side, side) | side <- [minBound ..]]

orderStatusText :: OrderStatus -> T.Text
orderStatusText Filled = "filled"

parseOrderStatus :: T.Text -> Maybe OrderStatus
parseOrderStatus raw = lookup raw [(orderStatusText status, status) | status <- [minBound ..]]

computeFee :: Double -> Double
computeFee cost = max 1.0 (cost * 0.0003)

submitOrder :: Maybe UserId -> OrderRequest -> Order
submitOrder owner request =
  either Rejected (PendingExecution . priceOrder owner) (validateRequest request)

advanceOrder :: Order -> OrderEvent -> Order
advanceOrder (PendingExecution priced) (FilledAt executedAt) = Executed (fillOrder executedAt priced)
advanceOrder settled _ = settled

validateRequest :: OrderRequest -> Either OrderError OrderRequest
validateRequest request
  | not (isListed code) = Left UnknownStockCode
  | orderReqLimitPrice request <= 0 = Left InvalidLimitPrice
  | quantity <= 0 || quantity > maximumQuantity = Left InvalidQuantity
  | otherwise = Right request {orderReqCode = code}
  where
    code = T.toUpper (T.strip (orderReqCode request))
    quantity = orderReqQuantity request

isListed :: T.Text -> Bool
isListed code = any ((== code) . specCode) stockListing

priceOrder :: Maybe UserId -> OrderRequest -> PricedOrder
priceOrder owner request =
  PricedOrder
    { pricedOwner = owner
    , pricedCode = orderReqCode request
    , pricedSide = orderReqSide request
    , pricedLimitPrice = orderReqLimitPrice request
    , pricedQuantity = orderReqQuantity request
    , pricedCost = cost
    , pricedFee = fee
    , pricedTotal = settlementTotal (orderReqSide request) cost fee
    }
  where
    cost = orderReqLimitPrice request * fromIntegral (orderReqQuantity request)
    fee = computeFee cost

settlementTotal :: OrderSide -> Double -> Double -> Double
settlementTotal Buy cost fee = cost + fee
settlementTotal Sell cost fee = max 0.0 (cost - fee)

fillOrder :: T.Text -> PricedOrder -> OrderRecord
fillOrder executedAt priced =
  OrderRecord
    { orderId = Nothing
    , orderUserId = pricedOwner priced
    , orderCode = pricedCode priced
    , orderSide = pricedSide priced
    , orderLimitPrice = pricedLimitPrice priced
    , orderQuantity = pricedQuantity priced
    , orderEstimatedCost = pricedCost priced
    , orderFee = pricedFee priced
    , orderTotalAmount = pricedTotal priced
    , orderStatus = Filled
    , orderCreatedAt = executedAt
    }
