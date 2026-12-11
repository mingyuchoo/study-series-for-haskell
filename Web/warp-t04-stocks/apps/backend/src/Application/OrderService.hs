module Application.OrderService
  ( OrderService (..)
  , mkOrderService
  ) where

import Application.Ports (OrderRepositoryPort (..))

import Data.Text qualified as T

import Domain.Order
  ( OrderError
  , OrderRecord
  , OrderRequest
  , validateAndBuildOrder
  )

data OrderService = OrderService
  { placeOrder :: Maybe Int -> OrderRequest -> IO (Either OrderError OrderRecord)
  , listOrders :: Maybe Int -> IO [OrderRecord]
  }

mkOrderService :: OrderRepositoryPort -> IO T.Text -> OrderService
mkOrderService repo nowIso =
  OrderService
    { placeOrder = handlePlace
    , listOrders = \mUid -> repoListOrders repo mUid 50
    }
  where
    handlePlace mUid req = do
      ts <- nowIso
      case validateAndBuildOrder mUid ts req of
        Left err -> pure (Left err)
        Right record -> Right <$> repoInsertOrder repo record
