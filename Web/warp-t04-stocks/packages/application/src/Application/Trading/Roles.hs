module Application.Trading.Roles
  ( OrderLedger (..)
  ) where

import Domain.SharedKernel (UserId)
import Domain.Trading.Order (OrderRecord)

data OrderLedger = OrderLedger
  { recordOrder :: OrderRecord -> IO OrderRecord
  , recentOrders :: Maybe UserId -> Int -> IO [OrderRecord]
  }
