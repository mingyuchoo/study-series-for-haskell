module Domain.Market.Access
  ( AccessError (..)
  , MarketAction (..)
  , MarketOwner (..)
  , authorize
  , ownerFor
  , ownerUserId
  ) where

import Domain.SharedKernel (UserId)

data MarketOwner
  = OwnedBy !UserId
  | Guest
  deriving stock (Eq, Ord, Show)

data MarketAction
  = ViewMarket
  | ControlMarket
  deriving stock (Eq, Show)

data AccessError
  = GuestMarketReadOnly
  deriving stock (Eq, Show)

ownerFor :: Maybe UserId -> MarketOwner
ownerFor = maybe Guest OwnedBy

ownerUserId :: MarketOwner -> Maybe UserId
ownerUserId (OwnedBy userId) = Just userId
ownerUserId Guest = Nothing

authorize :: MarketOwner -> MarketAction -> Either AccessError ()
authorize _ ViewMarket = Right ()
authorize (OwnedBy _) ControlMarket = Right ()
authorize Guest ControlMarket = Left GuestMarketReadOnly
