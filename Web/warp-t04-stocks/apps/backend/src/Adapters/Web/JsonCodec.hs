{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.JsonCodec
  ( FocusPayload (..)
  , SessionIdPayload (..)
  , decodeLoginInput
  , decodeOrderRequest
  , decodeRegisterInput
  , encodeAuthError
  , encodeAuthUser
  , encodeFocusEvent
  , encodeInitEvent
  , encodeOrderError
  , encodeOrderRecord
  , encodeRunningEvent
  , encodeStockHistory
  , encodeTickEvent
  ) where

import Data.Aeson
  ( FromJSON (..)
  , ToJSON (toJSON)
  , Value (Array)
  , decode
  , encode
  , object
  , withObject
  , (.:)
  , (.:?)
  , (.=)
  )
import Data.ByteString.Builder (Builder, byteString, lazyByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (toList)
import Data.Text qualified as T
import Data.Vector qualified as V

import Domain.Auth (AuthError (..), AuthUser (..), LoginInput (..), RegisterInput (..))
import Domain.MarketTypes
  ( BookLevel (..)
  , Breadth (..)
  , Candle (..)
  , OrderBook (..)
  , PulseDelta (..)
  , Quote (..)
  , SectorMean (..)
  , Stock (..)
  , TickDelta (..)
  , Trade (..)
  , TradeFlow (..)
  , sectorId
  )
import Domain.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , orderSideText
  , parseOrderSide
  )
import Domain.Simulation (MarketState (..), listOrderedStocks)

data FocusPayload = FocusPayload
  { fpSessionId :: !T.Text
  , fpCode :: !(Maybe T.Text)
  }

instance FromJSON FocusPayload where
  parseJSON = withObject "FocusPayload" $ \v ->
    FocusPayload
      <$> v .: "sessionId"
      <*> v .:? "code"

newtype SessionIdPayload = SessionIdPayload
  { spSessionId :: T.Text
  }

instance FromJSON SessionIdPayload where
  parseJSON = withObject "SessionIdPayload" $ \v ->
    SessionIdPayload <$> v .: "sessionId"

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

encodeAuthUser :: AuthUser -> Value
encodeAuthUser u =
  object
    [ "id" .= authUserId u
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
    , "userId" .= orderUserId r
    , "code" .= orderCode r
    , "side" .= orderSideText (orderSide r)
    , "limitPrice" .= orderLimitPrice r
    , "quantity" .= orderQuantity r
    , "estimatedCost" .= orderEstimatedCost r
    , "fee" .= orderFee r
    , "totalAmount" .= orderTotalAmount r
    , "status" .= orderStatus r
    , "createdAt" .= orderCreatedAt r
    ]

quoteValue :: Quote -> Value
quoteValue q =
  object
    [ "last" .= quoteLast q
    , "open" .= quoteOpen q
    , "high" .= quoteHigh q
    , "low" .= quoteLow q
    , "prevClose" .= quotePrevClose q
    , "volume" .= quoteVolume q
    , "turnover" .= quoteTurnover q
    , "dir" .= quoteDir q
    , "changedAt" .= quoteChangedAt q
    ]

candleTuple :: Candle -> Value
candleTuple c =
  Array $
    V.fromList
      [ toJSON (candleT c)
      , toJSON (candleO c)
      , toJSON (candleH c)
      , toJSON (candleL c)
      , toJSON (candleC c)
      , toJSON (candleV c)
      , toJSON (candleA c)
      ]

levelTuple :: BookLevel -> (Double, Int)
levelTuple lvl = (levelPrice lvl, levelSize lvl)

bookValue :: OrderBook -> Value
bookValue b =
  object
    [ "bids" .= map levelTuple (bookBids b)
    , "asks" .= map levelTuple (bookAsks b)
    ]

tradeTuple :: Trade -> (Int, Int, Double, Int, Int)
tradeTuple t = (tradeId t, tradeT t, tradePrice t, tradeSize t, tradeSide t)

flowValue :: TradeFlow -> Value
flowValue f =
  let (b0, b1, b2, b3) = flowBuy f
      (s0, s1, s2, s3) = flowSell f
   in object
        [ "buy" .= [b0, b1, b2, b3]
        , "sell" .= [s0, s1, s2, s3]
        ]

breadthValue :: Breadth -> Value
breadthValue b =
  object
    [ "up" .= breadthUp b
    , "down" .= breadthDown b
    , "flat" .= breadthFlat b
    ]

sectorMeanValue :: SectorMean -> Value
sectorMeanValue s =
  object
    [ "id" .= sectorMeanId s
    , "label" .= sectorMeanLabel s
    , "change" .= sectorMeanChange s
    ]

sseFrame :: Builder -> Value -> Builder
sseFrame eventName payload =
  byteString "event: "
    <> eventName
    <> byteString "\ndata: "
    <> lazyByteString (encode payload)
    <> byteString "\n\n"

encodeInitEvent :: T.Text -> Bool -> MarketState -> Builder
encodeInitEvent sid isRunning st =
  sseFrame (byteString "init") $
    object
      [ "sessionId" .= sid
      , "clock" .= marketClock st
      , "ticks" .= marketTicks st
      , "running" .= isRunning
      , "composite" .= marketComposite st
      , "focused" .= marketFocused st
      , "breadth" .= breadthValue (marketBreadth st)
      , "sectors" .= map sectorMeanValue (marketSectors st)
      , "book" .= bookValue (marketBook st)
      , "flow" .= flowValue (marketFlow st)
      , "trades" .= map tradeTuple (marketTrades st)
      , "stocks" .= map encodeStockInit (listOrderedStocks st)
      ]
  where
    encodeStockInit s =
      object
        [ "code" .= stockCode s
        , "name" .= stockName s
        , "sector" .= sectorId (stockSector s)
        , "tick" .= stockTick s
        , "q" .= quoteValue (stockQuote s)
        , "minutes" .= map candleTuple (toList (stockMinutes s))
        ]

encodeTickEvent :: Double -> TickDelta -> Builder
encodeTickEvent avgTickMs delta =
  sseFrame (byteString "tick") $
    object
      [ "clock" .= deltaClock delta
      , "ticks" .= deltaTicks delta
      , "composite" .= deltaComposite delta
      , "quotes" .= map encodeChangedQuote (deltaQuotes delta)
      , "book" .= fmap bookValue (deltaBook delta)
      , "trades" .= map tradeTuple (deltaNewTrades delta)
      , "pulse" .= fmap (encodePulse avgTickMs) (deltaPulse delta)
      ]
  where
    encodeChangedQuote (code, q, c) =
      (code, quoteValue q, candleTuple c)

encodePulse :: Double -> PulseDelta -> Value
encodePulse avgTickMs p =
  object
    [ "count" .= pulseCount p
    , "breadth" .= breadthValue (pulseBreadth p)
    , "sectors" .= map sectorMeanValue (pulseSectors p)
    , "flow" .= fmap flowValue (pulseFlow p)
    , "updates" .= pulseUpdatesPerSec p
    , "ms" .= avgTickMs
    ]

encodeFocusEvent :: MarketState -> Builder
encodeFocusEvent st =
  sseFrame (byteString "focus") $
    object
      [ "focused" .= marketFocused st
      , "book" .= bookValue (marketBook st)
      , "flow" .= flowValue (marketFlow st)
      , "trades" .= map tradeTuple (marketTrades st)
      ]

encodeRunningEvent :: Bool -> Builder
encodeRunningEvent isRunning =
  sseFrame (byteString "running") $
    object ["running" .= isRunning]

encodeStockHistory :: Stock -> Value
encodeStockHistory s =
  object
    [ "code" .= stockCode s
    , "days" .= map candleTuple (stockDays s)
    , "minutes" .= map candleTuple (toList (stockMinutes s))
    ]
