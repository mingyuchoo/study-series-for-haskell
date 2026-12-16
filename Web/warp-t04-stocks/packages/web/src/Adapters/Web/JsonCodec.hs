{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.JsonCodec
  ( FocusPayload (..)
  , decodeLoginInput
  , decodeOrderRequest
  , decodeRegisterInput
  , decodeUser
  , encodeAuthError
  , encodeAuthUser
  , encodeCandles
  , encodeFocusView
  , encodeMarketSnapshot
  , encodeOrderError
  , encodeOrderRecord
  , encodePulses
  , encodeQueryError
  , encodeSessions
  , encodeStockHistory
  , encodeStreamFrame
  , encodeTrades
  , encodeUser
  , encodeUsers
  ) where

import Application.Market.Stream (StreamFrame (..))

import Data.Aeson
  ( Encoding
  , FromJSON (..)
  , Value
  , decode
  , encode
  , fromEncoding
  , object
  , pairs
  , withObject
  , (.:)
  , (.:?)
  , (.=)
  )
import Data.Aeson.Encoding qualified as E
import Data.Aeson.Types (Parser)
import Data.ByteString.Builder (Builder, byteString, intDec)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (toList)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T

import Domain.Identity.Credentials
  ( AuthError (..)
  , AuthUser (..)
  , LoginInput (..)
  , RegisterInput (..)
  )
import Domain.Identity.User (User (..))
import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Query
  ( FocusView (..)
  , MarketSnapshot (..)
  , QueryError (..)
  , SessionSummary (..)
  , StockHistory (..)
  , StockSnapshot (..)
  )
import Domain.Market.Record (PulseRecord (..))
import Domain.Market.Types
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , MarketActivity
  , MarketId (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , SectorMean (..)
  , SessionClose (..)
  , TickDelta (..)
  , Trade (..)
  , TradeFlow (..)
  , isRunning
  , sectorId
  )
import Domain.SharedKernel (UserId (..))
import Domain.Trading.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , orderSideText
  , orderStatusText
  , parseOrderSide
  )

data FocusPayload = FocusPayload
  { fpSubscriberId :: !T.Text
  , fpCode :: !(Maybe T.Text)
  }

instance FromJSON FocusPayload where
  parseJSON = withObject "FocusPayload" $ \v ->
    FocusPayload
      <$> v .: "subscriberId"
      <*> v .:? "code"

data RegisterDto = RegisterDto
  { regDtoName :: !T.Text
  , regDtoEmail :: !T.Text
  , regDtoPassword :: !T.Text
  }

instance FromJSON RegisterDto where
  parseJSON = withObject "RegisterDto" $ \v ->
    RegisterDto
      <$> v .: "name"
      <*> v .: "email"
      <*> v .: "password"

data LoginDto = LoginDto
  { loginDtoEmail :: !T.Text
  , loginDtoPassword :: !T.Text
  }

instance FromJSON LoginDto where
  parseJSON = withObject "LoginDto" $ \v ->
    LoginDto
      <$> v .: "email"
      <*> v .: "password"

data OrderRequestDto = OrderRequestDto
  { ordDtoCode :: !T.Text
  , ordDtoSide :: !T.Text
  , ordDtoLimitPrice :: !Double
  , ordDtoQuantity :: !Int
  }

instance FromJSON OrderRequestDto where
  parseJSON = withObject "OrderRequestDto" $ \v ->
    OrderRequestDto
      <$> v .: "code"
      <*> v .: "side"
      <*> v .: "limitPrice"
      <*> v .: "quantity"

decodeRegisterInput :: LBS.ByteString -> Maybe RegisterInput
decodeRegisterInput bs =
  case decode bs of
    Nothing -> Nothing
    Just dto ->
      Just
        RegisterInput
          { registerName = regDtoName dto
          , registerEmail = regDtoEmail dto
          , registerPassword = regDtoPassword dto
          }

decodeLoginInput :: LBS.ByteString -> Maybe LoginInput
decodeLoginInput bs =
  case decode bs of
    Nothing -> Nothing
    Just dto ->
      Just
        LoginInput
          { loginEmail = loginDtoEmail dto
          , loginPassword = loginDtoPassword dto
          }

decodeOrderRequest :: LBS.ByteString -> Maybe OrderRequest
decodeOrderRequest bs =
  case decode bs of
    Nothing -> Nothing
    Just dto ->
      case parseOrderSide (ordDtoSide dto) of
        Nothing -> Nothing
        Just side ->
          Just
            OrderRequest
              { orderReqCode = ordDtoCode dto
              , orderReqSide = side
              , orderReqLimitPrice = ordDtoLimitPrice dto
              , orderReqQuantity = ordDtoQuantity dto
              }

newtype UserDto = UserDto User

instance FromJSON UserDto where
  parseJSON = withObject "User" $ \v ->
    fmap UserDto $
      User
        . fmap UserId
        <$> (v .:? "id" :: Parser (Maybe Int))
        <*> v .: "name"

decodeUser :: LBS.ByteString -> Maybe User
decodeUser body = (\(UserDto user) -> user) <$> decode body

userValue :: User -> Value
userValue user =
  object ["id" .= fmap userIdNumber (userId user), "name" .= userName user]

encodeUser :: User -> LBS.ByteString
encodeUser = encode . userValue

encodeUsers :: [User] -> LBS.ByteString
encodeUsers = encode . map userValue

encodeAuthUser :: AuthUser -> Value
encodeAuthUser u =
  object
    [ "id" .= userIdNumber (authUserId u)
    , "name" .= authUserName u
    , "email" .= authUserEmail u
    ]

encodeAuthError :: AuthError -> Value
encodeAuthError err = object ["error" .= msg]
  where
    msg :: T.Text
    msg = case err of
      EmptyName -> "Name is required."
      InvalidEmail -> "Please enter a valid email address."
      WeakPassword -> "Password must be at least 6 characters."
      DuplicateEmail -> "An account with that email already exists."
      InvalidCredentials -> "Invalid email or password."
      Unauthorized -> "Authentication required."

encodeOrderError :: OrderError -> Value
encodeOrderError err = object ["error" .= msg]
  where
    msg :: T.Text
    msg = case err of
      UnknownStockCode -> "Unknown stock symbol."
      InvalidLimitPrice -> "Limit price must be positive."
      InvalidQuantity -> "Quantity must be between 1 and 1,000,000."

encodeOrderRecord :: OrderRecord -> Value
encodeOrderRecord r =
  object
    [ "id" .= orderId r
    , "userId" .= fmap userIdNumber (orderUserId r)
    , "code" .= orderCode r
    , "side" .= orderSideText (orderSide r)
    , "limitPrice" .= orderLimitPrice r
    , "quantity" .= orderQuantity r
    , "estimatedCost" .= orderEstimatedCost r
    , "fee" .= orderFee r
    , "totalAmount" .= orderTotalAmount r
    , "status" .= orderStatusText (orderStatus r)
    , "createdAt" .= orderCreatedAt r
    ]

quoteEncoding :: Quote -> Encoding
quoteEncoding q =
  pairs $
    "last" .= quoteLast q
      <> "open" .= quoteOpen q
      <> "high" .= quoteHigh q
      <> "low" .= quoteLow q
      <> "prevClose" .= quotePrevClose q
      <> "volume" .= quoteVolume q
      <> "turnover" .= quoteTurnover q
      <> "dir" .= quoteDir q
      <> "changedAt" .= quoteChangedAt q

candleEncoding :: Candle -> Encoding
candleEncoding c =
  E.list
    id
    [ E.int (candleT c)
    , E.double (candleO c)
    , E.double (candleH c)
    , E.double (candleL c)
    , E.double (candleC c)
    , E.int (candleV c)
    , E.double (candleA c)
    ]

candlesEncoding :: (Foldable f) => f Candle -> Encoding
candlesEncoding = E.list candleEncoding . toList

levelEncoding :: BookLevel -> Encoding
levelEncoding lvl = E.list id [E.double (levelPrice lvl), E.int (levelSize lvl)]

bookEncoding :: OrderBook -> Encoding
bookEncoding b =
  pairs $
    E.pair "bids" (E.list levelEncoding (bookBids b))
      <> E.pair "asks" (E.list levelEncoding (bookAsks b))

tradeEncoding :: Trade -> Encoding
tradeEncoding t =
  E.list
    id
    [ E.int (tradeId t)
    , E.int (tradeT t)
    , E.double (tradePrice t)
    , E.int (tradeSize t)
    , E.int (tradeSide t)
    ]

tradesEncoding :: [Trade] -> Encoding
tradesEncoding = E.list tradeEncoding

flowEncoding :: TradeFlow -> Encoding
flowEncoding f =
  let (b0, b1, b2, b3) = flowBuy f
      (s0, s1, s2, s3) = flowSell f
   in pairs $
        "buy" .= [b0, b1, b2, b3]
          <> "sell" .= [s0, s1, s2, s3]

breadthEncoding :: Breadth -> Encoding
breadthEncoding b =
  pairs $
    "up" .= breadthUp b
      <> "down" .= breadthDown b
      <> "flat" .= breadthFlat b

sectorMeanEncoding :: SectorMean -> Encoding
sectorMeanEncoding s =
  pairs $
    "id" .= sectorMeanId s
      <> "label" .= sectorMeanLabel s
      <> "change" .= sectorMeanChange s

sseFrame :: Builder -> Encoding -> Builder
sseFrame eventName payload =
  byteString "event: "
    <> eventName
    <> byteString "\ndata: "
    <> fromEncoding payload
    <> byteString "\n\n"

stockSummaryEncoding :: StockSnapshot -> Encoding
stockSummaryEncoding s =
  pairs $
    "code" .= stockSnapshotCode s
      <> "name" .= stockSnapshotName s
      <> "sector" .= sectorId (stockSnapshotSector s)
      <> "tick" .= stockSnapshotTick s
      <> E.pair "q" (quoteEncoding (stockSnapshotQuote s))
      <> E.pair "minutes" (candlesEncoding (stockSnapshotMinutes s))

encodeStreamFrame :: StreamFrame -> Builder
encodeStreamFrame frame =
  case frame of
    HelloFrame viewer ticks ->
      sseFrame (byteString "hello") $ pairs ("subscriberId" .= viewer <> "ticks" .= ticks)
    TickFrame avgTickMs focus delta -> tickEvent avgTickMs focus delta
    SessionFrame closed sessionNo ->
      sseFrame (byteString "session") $
        pairs ("closedSessionNo" .= closedSessionNo closed <> "sessionNo" .= sessionNo)
    ActivityFrame activity -> activityEvent activity
    ResyncFrame ticks -> sseFrame (byteString "resync") $ pairs ("ticks" .= ticks)
    UnavailableFrame ->
      sseFrame (byteString "unavailable") $ pairs ("retryAfterMs" .= (2000 :: Int))

tickEvent :: Double -> Maybe T.Text -> TickDelta -> Builder
tickEvent avgTickMs mFocus delta =
  byteString "id: "
    <> intDec (deltaTicks delta)
    <> byteString "\n"
    <> sseFrame (byteString "tick") tickPayload
  where
    tickPayload =
      pairs $
        "clock" .= deltaClock delta
          <> "ticks" .= deltaTicks delta
          <> "composite" .= deltaComposite delta
          <> "focused" .= mFocus
          <> E.pair "quotes" (E.list changedQuoteEncoding (deltaQuotes delta))
          <> E.pair "book" (maybe E.null_ bookEncoding focusedBook)
          <> E.pair "trades" (tradesEncoding focusedTrades)
          <> E.pair "pulse" (maybe E.null_ (pulseEncoding avgTickMs mFocus) (deltaPulse delta))
    changedQuoteEncoding (code, q, c) =
      E.list id [E.text code, quoteEncoding q, candleEncoding c]
    focusedBook = mFocus >>= (`Map.lookup` deltaBooks delta)
    focusedTrades = filter (\t -> Just (tradeCode t) == mFocus) (deltaNewTrades delta)

activityEvent :: MarketActivity -> Builder
activityEvent activity =
  sseFrame (byteString "running") $ pairs ("running" .= isRunning activity)

pulseEncoding :: Double -> Maybe T.Text -> PulseDelta -> Encoding
pulseEncoding avgTickMs mFocus p =
  pairs $
    "count" .= pulseCount p
      <> E.pair "breadth" (breadthEncoding (pulseBreadth p))
      <> E.pair "sectors" (E.list sectorMeanEncoding (pulseSectors p))
      <> E.pair "flow" (maybe E.null_ flowEncoding focusedFlow)
      <> "updates" .= pulseUpdatesPerSec p
      <> "ms" .= avgTickMs
  where
    focusedFlow = mFocus >>= (`Map.lookup` pulseFlows p)

encodeStockHistory :: StockHistory -> LBS.ByteString
encodeStockHistory h =
  E.encodingToLazyByteString
    $ pairs
    $ "code" .= historyCode h
      <> E.pair "days" (candlesEncoding (historyDays h))
      <> E.pair "minutes" (candlesEncoding (historyMinutes h))

encodeMarketSnapshot :: MarketId -> MarketOwner -> MarketSnapshot -> LBS.ByteString
encodeMarketSnapshot (MarketId marketKey) owner snap =
  E.encodingToLazyByteString
    $ pairs
    $ "marketId" .= marketKey
      <> "owner" .= ownerLabel owner
      <> "sessionNo" .= snapshotSessionNo snap
      <> "ticks" .= snapshotTicks snap
      <> "clock" .= snapshotClock snap
      <> "running" .= isRunning (snapshotActivity snap)
      <> "composite" .= snapshotComposite snap
      <> E.pair "breadth" (breadthEncoding (snapshotBreadth snap))
      <> E.pair "sectors" (E.list sectorMeanEncoding (snapshotSectors snap))
      <> E.pair "stocks" (E.list stockSummaryEncoding (snapshotStocks snap))

ownerLabel :: MarketOwner -> T.Text
ownerLabel (OwnedBy _) = "user"
ownerLabel Guest = "guest"

encodeCandles :: [Candle] -> LBS.ByteString
encodeCandles = E.encodingToLazyByteString . candlesEncoding

encodeTrades :: [Trade] -> LBS.ByteString
encodeTrades = E.encodingToLazyByteString . tradesEncoding

encodeFocusView :: FocusView -> LBS.ByteString
encodeFocusView view =
  E.encodingToLazyByteString
    $ pairs
    $ "code" .= focusCode view
      <> E.pair "book" (maybe E.null_ bookEncoding (focusBook view))
      <> E.pair "flow" (maybe E.null_ flowEncoding (focusFlow view))
      <> E.pair "trades" (tradesEncoding (focusTrades view))

encodePulses :: [PulseRecord] -> LBS.ByteString
encodePulses = E.encodingToLazyByteString . E.list pulseRecordEncoding

pulseRecordEncoding :: PulseRecord -> Encoding
pulseRecordEncoding p =
  pairs $
    "pulse" .= pulseRecordNo p
      <> "clock" .= pulseRecordClock p
      <> "composite" .= pulseRecordComposite p
      <> E.pair "breadth" (breadthEncoding (pulseRecordBreadth p))
      <> E.pair "sectors" (E.list sectorMeanEncoding (pulseRecordSectors p))
      <> "updates" .= pulseRecordUpdatesPerSec p

encodeSessions :: [SessionSummary] -> LBS.ByteString
encodeSessions = E.encodingToLazyByteString . E.list sessionEncoding

sessionEncoding :: SessionSummary -> Encoding
sessionEncoding s =
  pairs $
    "sessionNo" .= summarySessionNo s
      <> "dayIndex" .= summaryDayIndex s
      <> "openedAt" .= summaryOpenedAt s
      <> "closedAt" .= summaryClosedAt s

encodeQueryError :: QueryError -> LBS.ByteString
encodeQueryError err =
  E.encodingToLazyByteString $ pairs ("error" .= describeQueryError err)

describeQueryError :: QueryError -> T.Text
describeQueryError (UnknownInterval raw) = "Unknown candle interval: " <> raw
describeQueryError (InvalidStockCode raw) = "Invalid stock code: " <> raw
describeQueryError (InvalidNumber name raw) = "Parameter " <> name <> " must be an integer: " <> raw
