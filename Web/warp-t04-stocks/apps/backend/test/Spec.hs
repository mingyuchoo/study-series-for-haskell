{-# LANGUAGE OverloadedStrings #-}

import Data.Aeson (Value, decode, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Map.Strict qualified as Map
import Data.Sequence qualified as Seq

import Domain.Auth
  ( AuthError (..)
  , RegisterInput (..)
  , hashPassword
  , validateRegister
  , verifyPassword
  )
import Domain.MarketTypes
  ( Breadth (..)
  , OrderBook (..)
  , Quote (..)
  , Stock (..)
  , TickDelta (..)
  , bookLevels
  , totalIssues
  )
import Domain.Order
  ( OrderError (..)
  , OrderRecord (..)
  , OrderRequest (..)
  , OrderSide (..)
  , computeFee
  , validateAndBuildOrder
  )
import Domain.Random (mkRng, nextLotSize, nextUniform)
import Domain.Simulation
  ( MarketState (..)
  , focusStock
  , initialMarket
  , listOrderedStocks
  , stepMarket
  )

import Flow ((<|))

import Lib (withUserApplication)

import Network.HTTP.Types
  ( HeaderName
  , hContentType
  , hCookie
  , methodGet
  , methodPost
  , status200
  , status201
  , status204
  , status401
  , status409
  )
import Network.HTTP.Types.Header (hSetCookie)
import Network.Wai (Request (..))
import Network.Wai.Test
  ( SRequest (..)
  , defaultRequest
  , request
  , runSession
  , setPath
  , simpleBody
  , simpleHeaders
  , simpleStatus
  , srequest
  )

import Test.Hspec

main :: IO ()
main = hspec spec

postJson :: ByteString -> [(HeaderName, ByteString)] -> LBS.ByteString -> SRequest
postJson path extraHeaders body =
  SRequest
    { simpleRequest =
        (setPath defaultRequest path)
          { requestMethod = methodPost
          , requestHeaders = (hContentType, "application/json") : extraHeaders
          }
    , simpleRequestBody = body
    }

getWithCookie :: ByteString -> ByteString -> Request
getWithCookie path cookieVal =
  (setPath defaultRequest path)
    { requestMethod = methodGet
    , requestHeaders = [(hCookie, cookieVal)]
    }

extractCookiePair :: [(HeaderName, ByteString)] -> Maybe ByteString
extractCookiePair hdrs =
  case lookup hSetCookie hdrs of
    Nothing -> Nothing
    Just raw -> Just (BS.takeWhile (/= 59) raw)

runSteps :: Int -> MarketState -> (MarketState, [TickDelta])
runSteps n st0 = go n st0 []
  where
    go k st acc
      | k <= 0 = (st, reverse acc)
      | otherwise =
          let (st1, d) = stepMarket st
           in go (k - 1) st1 (d : acc)

spec :: Spec
spec = do
  describe "Domain.Random" <| do
    it "is deterministic for the same seed" <| do
      let (u1, r1) = nextUniform (mkRng 42)
          (u2, _) = nextUniform (mkRng 42)
          (lot, _) = nextLotSize r1
      u1 `shouldBe` u2
      u1 `shouldSatisfy` (\v -> v >= 0.0 && v < 1.0)
      (lot `mod` 100) `shouldBe` 0
      lot `shouldSatisfy` (> 0)

  describe "Domain.Simulation" <| do
    it
      "initializes 22 stocks with 120 daily candles, 42 intraday minutes, and 160 breadth issues"
      <| do
        let st = initialMarket 12345 (Just "ORBX")
            stocks = listOrderedStocks st
            br = marketBreadth st
        length stocks `shouldBe` 22
        all (\s -> length (stockDays s) == 120) stocks `shouldBe` True
        all (\s -> Seq.length (stockMinutes s) == 42) stocks `shouldBe` True
        (breadthUp br + breadthDown br + breadthFlat br) `shouldBe` totalIssues
        length (marketSectors st) `shouldBe` 6
        length (bookBids (marketBook st)) `shouldBe` bookLevels
        length (bookAsks (marketBook st)) `shouldBe` bookLevels

    it "advances clock, preserves quote invariants, and emits pulse every 20 ticks" <| do
      let st0 = initialMarket 99 (Just "NVSM")
          (st20, deltas) = runSteps 20 st0
      marketTicks st20 `shouldBe` 20
      marketClock st20 `shouldBe` (marketClock st0 + 20)
      length (filter (\d -> case deltaPulse d of Just _ -> True; Nothing -> False) deltas)
        `shouldBe` 1
      case Map.lookup "NVSM" (marketStocks st20) of
        Nothing -> expectationFailure "NVSM missing"
        Just nvsm -> do
          let q = stockQuote nvsm
          quoteLow q `shouldSatisfy` (<= quoteLast q)
          quoteHigh q `shouldSatisfy` (>= quoteLast q)

    it "switches focused stock and resets trades cleanly" <| do
      let st0 = initialMarket 77 (Just "ORBX")
          (st1, _) = stepMarket st0
          st2 = focusStock (Just "LUMO") st1
      marketFocused st2 `shouldBe` Just "LUMO"
      marketTrades st2 `shouldBe` []
      length (bookBids (marketBook st2)) `shouldBe` bookLevels

  describe "Domain.Order" <| do
    it "computes fee with $1 minimum and builds valid buy and sell orders" <| do
      computeFee 1000.0 `shouldBe` 1.0
      abs (computeFee 100000.0 - 30.0) `shouldSatisfy` (< 1e-9)
      let req = OrderRequest "ORBX" Buy 50.0 500
      case validateAndBuildOrder (Just 1) "2026-12-11T00:00:00Z" req of
        Left err -> expectationFailure (show err)
        Right ord -> do
          orderEstimatedCost ord `shouldBe` 25000.0
          abs (orderFee ord - 7.5) `shouldSatisfy` (< 1e-9)
          abs (orderTotalAmount ord - 25007.5) `shouldSatisfy` (< 1e-9)

    it "rejects unknown symbols and non-positive inputs" <| do
      validateAndBuildOrder Nothing "t" (OrderRequest "NOPE" Buy 10.0 100)
        `shouldBe` Left UnknownStockCode
      validateAndBuildOrder Nothing "t" (OrderRequest "ORBX" Buy 0.0 100)
        `shouldBe` Left InvalidLimitPrice
      validateAndBuildOrder Nothing "t" (OrderRequest "ORBX" Buy 10.0 0)
        `shouldBe` Left InvalidQuantity

  describe "Domain.Auth" <| do
    it "validates registration input and verifies PBKDF2-SHA256 passwords" <| do
      validateRegister (RegisterInput "" "a@b.com" "secret1") `shouldBe` Left EmptyName
      validateRegister (RegisterInput "Ada" "bad-email" "secret1") `shouldBe` Left InvalidEmail
      validateRegister (RegisterInput "Ada" "a@b.com" "123") `shouldBe` Left WeakPassword
      let hashed = hashPassword "random-salt" "super-secret"
      verifyPassword "random-salt" hashed "super-secret" `shouldBe` True
      verifyPassword "random-salt" hashed "wrong-pass" `shouldBe` False

  describe "HTTP API integration" <| do
    it "keeps /api/users working for existing CRUD behavior" <| do
      withUserApplication ":memory:" $ \application -> do
        resp <- runSession (request (setPath defaultRequest "/api/users")) application
        simpleStatus resp `shouldBe` status200
        simpleBody resp `shouldBe` "[]"

    it "supports signup, duplicate rejection, login, me, logout, and per-user SQLite orders" <| do
      withUserApplication ":memory:" $ \application -> do
        regResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/register"
                  []
                  ( encode
                      ( object
                          [ "name" .= ("Ada" :: String)
                          , "email" .= ("ada@example.com" :: String)
                          , "password" .= ("secret123" :: String)
                          ]
                      )
                  )
            )
            application
        simpleStatus regResp `shouldBe` status201
        cookieHdr <- case extractCookiePair (simpleHeaders regResp) of
          Just c -> pure c
          Nothing -> expectationFailure "Missing Set-Cookie" >> pure ""

        dupResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/register"
                  []
                  ( encode
                      ( object
                          [ "name" .= ("Ada2" :: String)
                          , "email" .= ("ada@example.com" :: String)
                          , "password" .= ("secret123" :: String)
                          ]
                      )
                  )
            )
            application
        simpleStatus dupResp `shouldBe` status409

        meResp <- runSession (request (getWithCookie "/api/auth/me" cookieHdr)) application
        simpleStatus meResp `shouldBe` status200

        orderResp <-
          runSession
            ( srequest $
                postJson
                  "/api/orders"
                  [(hCookie, cookieHdr)]
                  ( encode
                      ( object
                          [ "code" .= ("ORBX" :: String)
                          , "side" .= ("buy" :: String)
                          , "limitPrice" .= (48.2 :: Double)
                          , "quantity" .= (500 :: Int)
                          ]
                      )
                  )
            )
            application
        simpleStatus orderResp `shouldBe` status201

        ordersResp <- runSession (request (getWithCookie "/api/orders" cookieHdr)) application
        simpleStatus ordersResp `shouldBe` status200
        case decode (simpleBody ordersResp) :: Maybe [Value] of
          Just [_] -> pure ()
          other -> expectationFailure ("Expected 1 saved order, got: " <> show other)

        guestOrders <- runSession (request (setPath defaultRequest "/api/orders")) application
        simpleStatus guestOrders `shouldBe` status200
        simpleBody guestOrders `shouldBe` "[]"

        logoutResp <-
          runSession
            (srequest (postJson "/api/auth/logout" [(hCookie, cookieHdr)] LBS.empty))
            application
        simpleStatus logoutResp `shouldBe` status204

        meAfter <- runSession (request (getWithCookie "/api/auth/me" cookieHdr)) application
        simpleStatus meAfter `shouldBe` status401

        loginResp <-
          runSession
            ( srequest $
                postJson
                  "/api/auth/login"
                  []
                  ( encode
                      (object ["email" .= ("ada@example.com" :: String), "password" .= ("secret123" :: String)])
                  )
            )
            application
        simpleStatus loginResp `shouldBe` status200

    it "serves stock 120d history JSON" <| do
      withUserApplication ":memory:" $ \application -> do
        resp <-
          runSession (request (setPath defaultRequest "/api/stocks/ORBX/history")) application
        simpleStatus resp `shouldBe` status200
        case decode (simpleBody resp) :: Maybe Value of
          Just _ -> pure ()
          Nothing -> expectationFailure "Invalid history JSON"
