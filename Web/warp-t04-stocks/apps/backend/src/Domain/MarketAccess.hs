module Domain.MarketAccess
  ( AccessError (..)
  , MarketAction (..)
  , MarketOwner (..)
  , authorize
  , ownerFor
  ) where

data MarketOwner
  = OwnedBy !Int
  | Guest
  deriving stock (Eq, Show)

data MarketAction
  = ViewMarket
  | ControlMarket
  deriving stock (Eq, Show)

data AccessError
  = GuestMarketReadOnly
  deriving stock (Eq, Show)

ownerFor :: Maybe Int -> MarketOwner
ownerFor = maybe Guest OwnedBy

authorize :: MarketOwner -> MarketAction -> Either AccessError ()
authorize _ ViewMarket = Right ()
authorize (OwnedBy _) ControlMarket = Right ()
authorize Guest ControlMarket = Left GuestMarketReadOnly
