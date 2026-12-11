module Application.Trading.OrderDesk
  ( OrderDeskRoles (..)
  , OrderService (..)
  , mkOrderService
  ) where

import Application.Clock (Clock (..))
import Application.Trading.Roles (OrderLedger (..))

import Domain.SharedKernel (UserId)
import Domain.Trading.Order
  ( Order (..)
  , OrderError
  , OrderEvent (..)
  , OrderRecord
  , OrderRequest
  , advanceOrder
  , submitOrder
  )

data OrderDeskRoles = OrderDeskRoles
  { orderLedger :: !OrderLedger
  , orderClock :: !Clock
  }

data OrderService = OrderService
  { placeOrder :: Maybe UserId -> OrderRequest -> IO (Either OrderError OrderRecord)
  , listOrders :: Maybe UserId -> IO [OrderRecord]
  }

recentOrderLimit :: Int
recentOrderLimit = 50

mkOrderService :: OrderDeskRoles -> OrderService
mkOrderService roles =
  OrderService
    { placeOrder = \trader -> settleOrder roles . submitOrder trader
    , listOrders = \trader -> recentOrders (orderLedger roles) trader recentOrderLimit
    }

settleOrder :: OrderDeskRoles -> Order -> IO (Either OrderError OrderRecord)
settleOrder roles order =
  case order of
    PendingExecution _ ->
      currentTimestamp (orderClock roles) >>= settleOrder roles . advanceOrder order . FilledAt
    Executed record -> Right <$> recordOrder (orderLedger roles) record
    Rejected err -> pure (Left err)
