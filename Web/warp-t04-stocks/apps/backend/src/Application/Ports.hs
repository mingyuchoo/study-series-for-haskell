module Application.Ports
  ( AuthRepositoryPort (..)
  , MarketFeedPort (..)
  , MarketQueryPort (..)
  , MarketRepositoryPort (..)
  , MarketRuntimePort (..)
  , MarketUpdate (..)
  , SaveOutcome (..)
  , OrderRepositoryPort (..)
  , UserRepositoryPort (..)
  ) where

import Data.Text qualified as T

import Domain.Auth (AuthUser)
import Domain.MarketAccess (MarketOwner)
import Domain.MarketQuery
  ( CandleQuery
  , FocusView
  , MarketSnapshot
  , SessionSummary
  , StockHistory
  )
import Domain.MarketRecord (MarketWriteBatch, PulseRecord, StoredMarket)
import Domain.MarketTypes (Candle, MarketId, TickDelta, Trade)
import Domain.Order (OrderRecord)
import Domain.Simulation (MarketState)
import Domain.UserModel (User)

data UserRepositoryPort = UserRepositoryPort
  { repoCreateUser :: User -> IO User
  , repoGetUser :: Int -> IO (Maybe User)
  , repoGetUsers :: IO [User]
  , repoUpdateUser :: User -> IO Bool
  , repoDeleteUser :: Int -> IO Bool
  }

data AuthRepositoryPort = AuthRepositoryPort
  { repoCreateAuthAccount
      :: T.Text -> T.Text -> T.Text -> T.Text -> T.Text -> IO (Either () AuthUser)
  , repoFindCredentialsByEmail :: T.Text -> IO (Maybe (AuthUser, T.Text, T.Text))
  , repoCreateAuthSession :: T.Text -> Int -> T.Text -> IO ()
  , repoFindUserByToken :: T.Text -> IO (Maybe AuthUser)
  , repoDeleteAuthSession :: T.Text -> IO ()
  }

data OrderRepositoryPort = OrderRepositoryPort
  { repoInsertOrder :: OrderRecord -> IO OrderRecord
  , repoListOrders :: Maybe Int -> Int -> IO [OrderRecord]
  }

data MarketQueryPort = MarketQueryPort
  { querySnapshot :: MarketId -> IO (Maybe MarketSnapshot)
  , queryStockHistory :: MarketId -> T.Text -> IO (Maybe StockHistory)
  , queryCandles :: MarketId -> T.Text -> CandleQuery -> IO (Maybe [Candle])
  , queryTrades :: MarketId -> T.Text -> Maybe Int -> Int -> IO (Maybe [Trade])
  , queryFocus :: MarketId -> T.Text -> IO (Maybe FocusView)
  , queryPulses :: MarketId -> Maybe Int -> Int -> IO (Maybe [PulseRecord])
  , querySessions :: MarketId -> IO (Maybe [SessionSummary])
  }

data MarketRepositoryPort = MarketRepositoryPort
  { repoFindMarket :: MarketOwner -> IO (Maybe MarketId)
  , repoCreateMarket :: MarketOwner -> StoredMarket -> IO MarketId
  , repoLoadMarket :: MarketId -> IO (Maybe StoredMarket)
  , repoSaveBatch :: MarketWriteBatch -> IO SaveOutcome
  , repoSaveRunning :: MarketId -> Bool -> IO ()
  }

data SaveOutcome
  = BatchSaved
  | MarketMissing
  deriving stock (Eq, Show)

data MarketUpdate
  = MarketBooted !MarketState !Bool
  | MarketAdvanced !MarketState !TickDelta
  | MarketRunningChanged !Bool

newtype MarketFeedPort = MarketFeedPort
  { feedPublish :: MarketId -> MarketUpdate -> IO ()
  }

newtype MarketRuntimePort = MarketRuntimePort
  { runtimeSetRunning :: MarketId -> Bool -> IO ()
  }
