{-# LANGUAGE OverloadedStrings #-}

import Bootstrap (withApplication)
import Bootstrap.Config
  ( AppConfig (..)
  , defaultConfig
  , defaultShardCount
  , parseBool
  , shardSettingsFor
  )
import Bootstrap.StatsReporter (RuntimeStats (..), formatRuntimeStats)

import Data.Aeson (Value (..), decode, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Map.Strict qualified as Map
import Data.Text qualified as T

import Infrastructure.Database.Footprint (DatabaseFootprint (..))
import Infrastructure.Database.MarketShards (ShardSettings (..))

import Network.HTTP.Types
  ( HeaderName
  , hContentType
  , hCookie
  , methodGet
  , methodPost
  , methodPut
  , status200
  , status201
  , status204
  , status400
  , status401
  , status403
  , status404
  , status409
  )
import Network.HTTP.Types.Header (hSetCookie)
import Network.Wai (Application, Request (..))
import Network.Wai.Test
  ( SRequest (..)
  , SResponse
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

putJson :: ByteString -> LBS.ByteString -> SRequest
putJson path body =
  SRequest
    { simpleRequest =
        (setPath defaultRequest path)
          { requestMethod = methodPut
          , requestHeaders = [(hContentType, "application/json")]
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
extractCookiePair headers = BS.takeWhile (/= 59) <$> lookup hSetCookie headers

getJson :: ByteString -> Application -> IO SResponse
getJson path = runSession (request (setPath defaultRequest path))

spec :: Spec
spec = do
  describe "Bootstrap" $ do
    it "formats runtime stats as one log line" $
      formatRuntimeStats
        RuntimeStats
          { statsFootprint =
              DatabaseFootprint
                { footprintFileBytes = 3 * 1024 * 1024
                , footprintFreeBytes = 512 * 1024
                , footprintWalBytes = 0
                }
          , statsActiveMarkets = 2
          }
        `shouldBe` "stats db=3.0MB free=0.5MB wal=0.0MB active_markets=2"

    it "parses boolean environment flags" $
      map parseBool ["true", "1", "FALSE", "0", "maybe"]
        `shouldBe` [Just True, Just True, Just False, Just False, Nothing]

    it "derives the market shard count from the CPU capabilities" $
      map defaultShardCount [1, 2, 3, 6, 9, 12, 32] `shouldBe` [1, 1, 1, 2, 3, 4, 8]

    it "uses a faster default tick cadence with single-tick commits" $ do
      marketTickMs defaultConfig `shouldBe` 20
      marketBatchTicks defaultConfig `shouldBe` 1

    it "splits the reader pool across the market shards" $
      shardSettingsFor
        defaultConfig {dbPath = "data/users.db", dbReaderCount = 12, dbMarketShards = 4}
        `shouldBe` ShardSettings
          { shardMainPath = "data/users.db"
          , shardRequestedCount = 4
          , shardReaderCount = 6
          }

  describe "HTTP API integration" $ do
    it "keeps /api/users working for existing CRUD behavior" $ do
      withApplication ":memory:" $ \application -> do
        resp <- runSession (request (setPath defaultRequest "/api/users")) application
        simpleStatus resp `shouldBe` status200
        simpleBody resp `shouldBe` "[]"

    it "supports signup, duplicate rejection, login, me, logout, and per-user SQLite orders" $ do
      withApplication ":memory:" $ \application -> do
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

    it "serves market queries for the requester's market" $ do
      withApplication ":memory:" $ \application -> do
        snapshot <- getJson "/api/market/snapshot" application
        simpleStatus snapshot `shouldBe` status200
        let fields = decode (simpleBody snapshot) :: Maybe (Map.Map T.Text Value)
        (Map.lookup "owner" =<< fields) `shouldBe` Just (String "guest")
        (Map.lookup "ticks" =<< fields) `shouldBe` Just (Number 0)
        sessions <- getJson "/api/market/sessions" application
        simpleStatus sessions `shouldBe` status200
        fmap length (decode (simpleBody sessions) :: Maybe [Value]) `shouldBe` Just 1
        candles <- getJson "/api/stocks/LUMO/candles?interval=1d&limit=7" application
        simpleStatus candles `shouldBe` status200
        fmap length (decode (simpleBody candles) :: Maybe [Value]) `shouldBe` Just 7
        focusView <- getJson "/api/stocks/lumo/focus" application
        simpleStatus focusView `shouldBe` status200

    it "rejects malformed market queries and reports unknown stocks" $ do
      withApplication ":memory:" $ \application -> do
        simpleStatus <$> getJson "/api/stocks/LUMO/candles?interval=5m" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/LUMO/trades?limit=abc" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/BAD-CODE/history" application
          `shouldReturn` status400
        simpleStatus <$> getJson "/api/stocks/ZZZZ/focus" application
          `shouldReturn` status404

    it "serves stock 120d history JSON" $ do
      withApplication ":memory:" $ \application -> do
        resp <-
          runSession (request (setPath defaultRequest "/api/stocks/ORBX/history")) application
        simpleStatus resp `shouldBe` status200
        case decode (simpleBody resp) :: Maybe Value of
          Just _ -> pure ()
          Nothing -> expectationFailure "Invalid history JSON"

    it "round-trips users through the CRUD endpoints" $ do
      withApplication ":memory:" $ \application -> do
        created <-
          runSession
            (srequest (postJson "/api/users" [] (encode (object ["name" .= ("Ada" :: String)]))))
            application
        simpleStatus created `shouldBe` status201
        decode (simpleBody created)
          `shouldBe` Just (object ["id" .= (1 :: Int), "name" .= ("Ada" :: String)])
        renamed <-
          runSession
            ( srequest
                (putJson "/api/users/1" (encode (object ["name" .= ("Ada L." :: String)])))
            )
            application
        simpleStatus renamed `shouldBe` status200
        fetched <- getJson "/api/users/1" application
        decode (simpleBody fetched)
          `shouldBe` Just (object ["id" .= (1 :: Int), "name" .= ("Ada L." :: String)])
        simpleStatus <$> getJson "/api/users/abc" application `shouldReturn` status400
        simpleStatus <$> getJson "/api/users/99" application `shouldReturn` status404

    it "keeps the guest market read-only" $ do
      withApplication ":memory:" $ \application -> do
        paused <- runSession (srequest (postJson "/api/market/pause" [] LBS.empty)) application
        simpleStatus paused `shouldBe` status403
