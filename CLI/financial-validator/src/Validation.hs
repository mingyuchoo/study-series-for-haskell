module Validation
    ( approveTransaction
    , processTransaction
    , rejectTransaction
    , updateAccountBalance
    , validateAccountStatus
    , validateAmount
    , validateBalance
    , validateDailyLimit
    , validateTransaction
    , withValidation
    ) where

import           Types

validateTransaction :: Account -> Transaction -> ValidationResult
validateTransaction account tx =
  tx `withValidation` [ validateAmount
                      , validateBalance account
                      , validateDailyLimit account
                      , validateAccountStatus account
                      ]

withValidation :: Transaction -> [Transaction -> ValidationResult] -> ValidationResult
withValidation tx validators = foldl chain (Right tx) validators
  where
    chain (Left err) _        = Left err
    chain (Right t) validator = validator t

validateAmount :: Transaction -> ValidationResult
validateAmount tx@(Transaction _ _ _ amount _ _) | amount <= 0          = Left InvalidAmount
                                                 | amount > USD 1000000 = Left InvalidAmount
                                                 | otherwise            = Right tx

validateBalance :: Account -> Transaction -> ValidationResult
validateBalance account tx@(Transaction _ _ txType' amount _ _) =
  case txType' of
    Withdrawal -> checkBalance amount
    Transfer _ -> checkBalance amount
    Payment _  -> checkBalance amount
    Deposit    -> Right tx
  where
    checkBalance amt | accBalance account >= amt = Right tx
                     | otherwise                 = Left InsufficientFunds

validateDailyLimit :: Account -> Transaction -> ValidationResult
validateDailyLimit account tx@(Transaction _ _ txType' amount _ _) =
  case txType' of
    Withdrawal -> checkLimit
    Transfer _ -> checkLimit
    Payment _  -> checkLimit
    Deposit    -> Right tx
  where
    checkLimit | newSpent <= accDailyLimit account = Right tx
               | otherwise                         = Left DailyLimitExceeded
    newSpent = accDailySpent account + amount

validateAccountStatus :: Account -> Transaction -> ValidationResult
validateAccountStatus _ tx = Right tx

approveTransaction :: Transaction -> Transaction
approveTransaction tx = tx { txStatus = Approved }

rejectTransaction :: RejectionReason -> Transaction -> Transaction
rejectTransaction reason tx = tx { txStatus = Rejected reason }

processTransaction :: Account -> Transaction -> Transaction
processTransaction account tx =
  case validateTransaction account tx of
    Right validTx -> approveTransaction validTx
    Left reason   -> rejectTransaction reason tx

updateAccountBalance :: Transaction -> Account -> Account
updateAccountBalance (Transaction _ _ txType' amount _ status) account =
  case status of
    Approved ->
      case txType' of
        Withdrawal -> account { accBalance    = accBalance account - amount
                              , accDailySpent = accDailySpent account + amount
                              }
        Transfer _ -> account { accBalance    = accBalance account - amount
                              , accDailySpent = accDailySpent account + amount
                              }
        Payment _  -> account { accBalance    = accBalance account - amount
                              , accDailySpent = accDailySpent account + amount
                              }
        Deposit    -> account { accBalance = accBalance account + amount
                              }
    _ -> account
