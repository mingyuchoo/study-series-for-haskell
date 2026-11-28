module Settlement
    ( analyzeTransactionsByHour
    , calculateTotalVolume
    , countRejectionReasons
    , detectSuspiciousPatterns
    , generateSettlementReport
    , isApproved
    , isRapidTransaction
    , isRejected
    , monthlyTransactionSummary
    , settlTransaction
    , settleDailyAccount
    , settleTransactions
    , updateAccountAfterSettlement
    ) where

import           Data.Function (on)
import           Data.List     (groupBy, sortBy)
import qualified Data.Map      as Map
import           Data.Time     (UTCTime)

import           Types

generateSettlementReport :: UTCTime -> [Transaction] -> SettlementReport
generateSettlementReport date transactions =
  SettlementReport
    { reportDate = date
    , totalTransactions = length transactions
    , totalApproved = length approvedTxs
    , totalRejected = length rejectedTxs
    , totalVolume = calculateTotalVolume approvedTxs
    , rejectionReasons = countRejectionReasons rejectedTxs
    }
  where
    approvedTxs = filter isApproved transactions
    rejectedTxs = filter isRejected transactions

isApproved :: Transaction -> Bool
isApproved tx = txStatus tx == Approved

isRejected :: Transaction -> Bool
isRejected tx =
  case txStatus tx of
    Rejected _ -> True
    _          -> False

calculateTotalVolume :: [Transaction] -> USD
calculateTotalVolume = foldr (\tx acc -> acc + txAmount tx) (USD 0)

countRejectionReasons :: [Transaction] -> [(RejectionReason, Int)]
countRejectionReasons transactions =
  Map.toList $ foldr countReason Map.empty transactions
  where
    countReason tx acc = case txStatus tx of
      Rejected reason -> Map.insertWith (+) reason 1 acc
      _               -> acc

settleDailyAccount :: Account -> [Transaction] -> Account
settleDailyAccount account transactions =
  foldr updateAccountAfterSettlement resetAccount approvedTxs
  where
    approvedTxs = filter isApproved transactions
    resetAccount = account { accDailySpent = USD 0 }

updateAccountAfterSettlement :: Transaction -> Account -> Account
updateAccountAfterSettlement tx account =
  case txStatus tx of
    Settled  -> account
    Approved -> account
    _        -> account

settlTransaction :: Transaction -> Transaction
settlTransaction tx =
  case txStatus tx of
    Approved -> tx { txStatus = Settled }
    _        -> tx

settleTransactions :: [Transaction] -> [Transaction]
settleTransactions = map settlTransaction . filter isApproved

analyzeTransactionsByHour :: [Transaction] -> Map.Map Int Int
analyzeTransactionsByHour transactions =
  foldr countByHour Map.empty transactions
  where
    countByHour _tx acc =
      let hour = 0
      in Map.insertWith (+) hour 1 acc

detectSuspiciousPatterns :: [Transaction] -> [Transaction]
detectSuspiciousPatterns transactions =
  filter isSuspicious transactions
  where
    isSuspicious tx =
      let amount = txAmount tx
      in amount > USD 50000
         || isRapidTransaction tx transactions

isRapidTransaction :: Transaction -> [Transaction] -> Bool
isRapidTransaction _ _ = False

monthlyTransactionSummary :: [Transaction] -> [(String, Int, USD)]
monthlyTransactionSummary transactions =
  let grouped = groupBy ((==) `on` getMonth) $ sortBy (compare `on` getMonth) transactions
  in map summarizeGroup grouped
  where
    getMonth :: Transaction -> String
    getMonth _tx = "2024-01"
    summarizeGroup group =
      case group of
        []            -> ("", 0, USD 0)
        (firstTx : _) -> (getMonth firstTx , length group , calculateTotalVolume group)
