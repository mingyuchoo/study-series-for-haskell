{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.AccountsSpec
  ( spec
  ) where

import Adapters.Sqlite.Fixtures (TestStore (..), withDatabase, withStore)
import Adapters.Sqlite.IdentityStore (sqliteAccountRegistry, sqliteSessionRegistry)
import Adapters.Sqlite.OrderLedger (sqliteOrderLedger)
import Adapters.Sqlite.UserDirectory (sqliteUserDirectory)

import Application.Identity.Roles
  ( AccountConflict (..)
  , AccountRegistry (..)
  , SessionRegistry (..)
  , UserDirectory (..)
  )
import Application.Trading.Roles (OrderLedger (..))

import Domain.Identity.Credentials
  ( AuthUser (..)
  , Credential (..)
  , NewAccount (..)
  , PasswordHash (..)
  , Salt (..)
  , SessionToken (..)
  , StoredCredential (..)
  )
import Domain.Identity.User (User (..))
import Domain.SharedKernel (UserId (..))
import Domain.Trading.Order
  ( Order (..)
  , OrderEvent (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , advanceOrder
  , submitOrder
  )

import Test.Hspec

adaAccount :: NewAccount
adaAccount =
  NewAccount
    { newAccountName = "Ada"
    , newAccountEmail = "ada@example.com"
    , newAccountCredential = Credential (Salt "salt") (PasswordHash "hash")
    , newAccountOpenedAt = "2026-12-12T00:00:00Z"
    }

filledOrder :: Maybe UserId -> IO OrderRecord
filledOrder owner =
  case advanceOrder (submitOrder owner (OrderRequest "ORBX" Buy 48.2 500)) (FilledAt "t") of
    Executed record -> pure record
    other -> fail ("expected an executed order, got " <> show other)

spec :: Spec
spec = do
  describe "Adapters.Sqlite.IdentityStore" $ do
    it "opens accounts, finds their credentials, and refuses duplicate emails" $
      withDatabase $ \db -> do
        let registry = sqliteAccountRegistry db
        opened <- openAccount registry adaAccount
        case opened of
          Left conflict -> expectationFailure (show conflict)
          Right user -> do
            authUserEmail user `shouldBe` "ada@example.com"
            findCredential registry "ada@example.com"
              `shouldReturn` Just (StoredCredential user (newAccountCredential adaAccount))
        openAccount registry adaAccount `shouldReturn` Left EmailAlreadyRegistered
        findCredential registry "bob@example.com" `shouldReturn` Nothing

    it "resolves and closes sessions" $
      withDatabase $ \db -> do
        opened <- openAccount (sqliteAccountRegistry db) adaAccount
        user <- either (fail . show) pure opened
        let sessions = sqliteSessionRegistry db
            token = SessionToken "token-1"
        openSession sessions token (authUserId user) "2026-12-12T00:00:00Z"
        resolveSession sessions token `shouldReturn` Just user
        closeSession sessions token
        resolveSession sessions token `shouldReturn` Nothing

  describe "Adapters.Sqlite.UserDirectory" $
    it "stores, renames, lists, and removes users" $
      withStore $ \store -> do
        let directory = sqliteUserDirectory (storeMain store) (storeShards store)
        stored <- storeUser directory (User Nothing "Ada")
        target <- maybe (fail "missing id") pure (userId stored)
        renameUser directory stored {userName = "Ada L."} `shouldReturn` True
        findUser directory target `shouldReturn` Just stored {userName = "Ada L."}
        map userName <$> listUsers directory `shouldReturn` ["Ada L."]
        removeUser directory target `shouldReturn` True
        removeUser directory target `shouldReturn` False
        renameUser directory (User Nothing "nobody") `shouldReturn` False

  describe "Adapters.Sqlite.OrderLedger" $
    it "records orders and lists them per owner, newest first" $
      withStore $ \store -> do
        let db = storeMain store
        stored <- storeUser (sqliteUserDirectory db (storeShards store)) (User Nothing "Ada")
        owner <- maybe (fail "missing id") pure (userId stored)
        let ledger = sqliteOrderLedger db
        first <- recordOrder ledger =<< filledOrder (Just owner)
        second <- recordOrder ledger =<< filledOrder (Just owner)
        guest <- recordOrder ledger =<< filledOrder Nothing
        recentOrders ledger (Just owner) 50 `shouldReturn` [second, first]
        recentOrders ledger (Just owner) 1 `shouldReturn` [second]
        recentOrders ledger Nothing 50 `shouldReturn` [guest]
