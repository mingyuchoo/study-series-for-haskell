{-# LANGUAGE GeneralizedNewtypeDeriving #-}

module Types
    ( Account (..)
    , AccountId (..)
    , KRW (..)
    , RejectionReason (..)
    , SettlementReport (..)
    , Transaction (..)
    , TransactionId (..)
    , TransactionStatus (..)
    , TransactionType (..)
    , USD (..)
    , ValidationResult
    ) where

import qualified Data.Text as T
import           Data.Time (UTCTime)

newtype USD = USD Double
     deriving (Eq, Num, Ord, Show)

newtype KRW = KRW Double
     deriving (Eq, Num, Ord, Show)

newtype TransactionId = TransactionId T.Text
     deriving (Eq, Ord, Show)

newtype AccountId = AccountId T.Text
     deriving (Eq, Ord, Show)

data TransactionType = Deposit
                     | Withdrawal
                     | Transfer AccountId
                     | Payment T.Text
     deriving (Eq, Show)

data TransactionStatus = Pending
                       | Approved
                       | Rejected RejectionReason
                       | Settled
     deriving (Eq, Show)

data RejectionReason = InsufficientFunds
                     | DailyLimitExceeded
                     | SuspiciousActivity
                     | InvalidAccount
                     | InvalidAmount
     deriving (Eq, Ord, Show)

data Transaction = Transaction { txId        :: TransactionId
                               , txFrom      :: AccountId
                               , txType      :: TransactionType
                               , txAmount    :: USD
                               , txTimestamp :: UTCTime
                               , txStatus    :: TransactionStatus
                               }
     deriving (Eq, Show)

data Account = Account { accId         :: AccountId
                       , accBalance    :: USD
                       , accDailyLimit :: USD
                       , accDailySpent :: USD
                       }
     deriving (Eq, Show)

type ValidationResult = Either RejectionReason Transaction

data SettlementReport = SettlementReport { reportDate :: UTCTime
                                         , totalTransactions :: Int
                                         , totalApproved :: Int
                                         , totalRejected :: Int
                                         , totalVolume :: USD
                                         , rejectionReasons :: [(RejectionReason, Int)]
                                         }
     deriving (Eq, Show)
