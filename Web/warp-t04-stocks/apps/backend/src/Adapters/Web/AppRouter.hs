{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.AppRouter
  ( AppDeps (..)
  , app
  ) where

import Adapters.Web.JsonCodec
  ( FocusPayload (..)
  , decodeLoginInput
  , decodeOrderRequest
  , decodeRegisterInput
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
  , encodeTrades
  )
import Adapters.Web.MarketStream (streamMarket)

import Application.AuthService (AuthService (..))
import Application.MarketAccessService (MarketAccessService (..), ResolvedMarket (..))
import Application.MarketControlService (MarketControlService (..))
import Application.MarketQueryService (CandleRequest (..), MarketQueryService (..))
import Application.OrderService (OrderService (..))
import Application.UserService (UserService (..))

import Control.Exception (SomeException, catch)

import Data.Aeson (decode, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Builder (toLazyByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

import Domain.Auth (AuthError (..), AuthUser (..))
import Domain.MarketAccess (AccessError (..))
import Domain.MarketQuery (QueryError, QueryFailure (..), parseOptionalInt)
import Domain.UserModel (User (..))

import Flow ((<|))

import Infrastructure.Market.MarketBroadcast
  ( MarketBroadcast
  , requestFocus
  , withSubscription
  )
import Infrastructure.Market.MarketSupervisor (MarketSupervisor, withActiveMarket)

import Network.HTTP.Types
  ( Header
  , Status
  , methodDelete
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
import Network.HTTP.Types.Header (hContentType, hCookie, hSetCookie)
import Network.Wai
  ( Application
  , Request (..)
  , Response
  , ResponseReceived
  , responseFile
  , responseLBS
  , responseStream
  , strictRequestBody
  )

import System.FilePath (joinPath, (</>))
import Text.Read (readMaybe)

import Web.Cookie
  ( SetCookie (..)
  , defaultSetCookie
  , parseCookies
  , renderSetCookie
  , sameSiteLax
  )

data AppDeps = AppDeps
  { depsAssetsDir :: !FilePath
  , depsUserService :: !UserService
  , depsAuthService :: !AuthService
  , depsOrderService :: !OrderService
  , depsMarketAccess :: !MarketAccessService
  , depsMarketControl :: !MarketControlService
  , depsMarketQuery :: !MarketQueryService
  , depsMarketSupervisor :: !MarketSupervisor
  , depsMarketBroadcast :: !MarketBroadcast
  }

sessionCookieName :: ByteString
sessionCookieName = "warp_session"

app :: AppDeps -> Application
app deps request respond =
  case requestMethod request of
    method
      | method == methodGet -> handleGet deps request respond
      | method == methodPost -> handlePost deps request respond
      | method == methodPut -> handlePut deps request respond
      | method == methodDelete -> handleDelete deps request respond
      | otherwise ->
          respond
            <| jsonResponse status404 []
            <| encode (object ["error" .= ("Method not supported" :: T.Text)])

handleGet :: AppDeps -> Application
handleGet deps request respond =
  case pathInfo request of
    ["api", "users"] -> do
      users <- getUsers (depsUserService deps)
      respond <| jsonResponse status200 [] <| encode users
    ["api", "users", userIdTxt] ->
      case readMaybe (T.unpack userIdTxt) of
        Just uid -> do
          mUser <- getUser (depsUserService deps) uid
          case mUser of
            Just u -> respond <| jsonResponse status200 [] <| encode u
            Nothing ->
              respond
                <| jsonResponse status404 []
                <| encode (object ["error" .= ("User not found" :: T.Text)])
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid user ID" :: T.Text)])
    ["api", "auth", "me"] -> do
      mUser <- resolveAuthUser (depsAuthService deps) request
      case mUser of
        Just u -> respond <| jsonResponse status200 [] <| encode (object ["user" .= encodeAuthUser u])
        Nothing -> respond <| jsonResponse status401 [] <| encode (encodeAuthError Unauthorized)
    ["api", "orders"] -> do
      mUser <- resolveAuthUser (depsAuthService deps) request
      orders <- listOrders (depsOrderService deps) (fmap authUserId mUser)
      respond <| jsonResponse status200 [] <| encode (map encodeOrderRecord orders)
    ["api", "market", "stream"] ->
      handleMarketStream deps request respond
    ["api", "market", "snapshot"] ->
      answerMarketQuery
        deps
        request
        respond
        (\market -> encodeMarketSnapshot (resolvedMarketId market) (resolvedOwner market))
        (Right . fetchSnapshot (depsMarketQuery deps) . resolvedMarketId)
    ["api", "market", "pulses"] ->
      answerMarketQuery deps request respond (const encodePulses) <| \market -> do
        session <- queryInt "session" request
        limit <- queryInt "limit" request
        pure (fetchPulses (depsMarketQuery deps) (resolvedMarketId market) session limit)
    ["api", "market", "sessions"] ->
      answerMarketQuery deps request respond (const encodeSessions) <| \market ->
        Right (fetchSessions (depsMarketQuery deps) (resolvedMarketId market))
    ["api", "stocks", code, "history"] ->
      answerMarketQuery deps request respond (const encodeStockHistory) <| \market ->
        Right (fetchStockHistory (depsMarketQuery deps) (resolvedMarketId market) code)
    ["api", "stocks", code, "candles"] ->
      answerMarketQuery deps request respond (const encodeCandles) <| \market -> do
        session <- queryInt "session" request
        before <- queryInt "before" request
        limit <- queryInt "limit" request
        let candleRequest =
              CandleRequest
                { requestInterval = fromMaybe "1m" (lookupQueryParam "interval" request)
                , requestSession = session
                , requestBefore = before
                , requestLimit = limit
                }
        pure (fetchCandles (depsMarketQuery deps) (resolvedMarketId market) code candleRequest)
    ["api", "stocks", code, "trades"] ->
      answerMarketQuery deps request respond (const encodeTrades) <| \market -> do
        before <- queryInt "before" request
        limit <- queryInt "limit" request
        pure (fetchTrades (depsMarketQuery deps) (resolvedMarketId market) code before limit)
    ["api", "stocks", code, "focus"] ->
      answerMarketQuery deps request respond (const encodeFocusView) <| \market ->
        Right (fetchFocus (depsMarketQuery deps) (resolvedMarketId market) code)
    ["styles.css"] -> respond (staticFile (depsAssetsDir deps) "text/css; charset=utf-8" "styles.css")
    ["elm.js"] ->
      respond (staticFile (depsAssetsDir deps) "application/javascript; charset=utf-8" "elm.js")
    "js" : rest
      | isSafeRelativePath rest ->
          respond
            ( staticFile
                (depsAssetsDir deps)
                "application/javascript; charset=utf-8"
                (joinPath ("js" : map T.unpack rest))
            )
    _ -> respond (staticFile (depsAssetsDir deps) "text/html; charset=utf-8" "index.html")

handlePost :: AppDeps -> Application
handlePost deps request respond =
  case pathInfo request of
    ["api", "users"] -> do
      body <- strictRequestBody request
      case decode body of
        Just user -> do
          newUser <- createUser (depsUserService deps) user
          respond <| jsonResponse status201 [] <| encode newUser
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid user data" :: T.Text)])
    ["api", "auth", "register"] -> do
      body <- strictRequestBody request
      case decodeRegisterInput body of
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid registration payload" :: T.Text)])
        Just inp -> do
          result <- registerUser (depsAuthService deps) inp
          case result of
            Left DuplicateEmail ->
              respond <| jsonResponse status409 [] <| encode (encodeAuthError DuplicateEmail)
            Left err ->
              respond <| jsonResponse status400 [] <| encode (encodeAuthError err)
            Right (user, token) ->
              respond
                <| jsonResponse status201 [setSessionCookieHeader token]
                <| encode (object ["user" .= encodeAuthUser user])
    ["api", "auth", "login"] -> do
      body <- strictRequestBody request
      case decodeLoginInput body of
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid login payload" :: T.Text)])
        Just inp -> do
          result <- loginUser (depsAuthService deps) inp
          case result of
            Left InvalidCredentials ->
              respond <| jsonResponse status401 [] <| encode (encodeAuthError InvalidCredentials)
            Left err ->
              respond <| jsonResponse status400 [] <| encode (encodeAuthError err)
            Right (user, token) ->
              respond
                <| jsonResponse status200 [setSessionCookieHeader token]
                <| encode (object ["user" .= encodeAuthUser user])
    ["api", "auth", "logout"] -> do
      for_ (extractSessionCookie request) (logoutToken (depsAuthService deps))
      respond <| responseLBS status204 [clearSessionCookieHeader] LBS.empty
    ["api", "orders"] -> do
      mUser <- resolveAuthUser (depsAuthService deps) request
      body <- strictRequestBody request
      case decodeOrderRequest body of
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid order payload" :: T.Text)])
        Just ordReq -> do
          result <- placeOrder (depsOrderService deps) (fmap authUserId mUser) ordReq
          case result of
            Left err -> respond <| jsonResponse status400 [] <| encode (encodeOrderError err)
            Right saved -> respond <| jsonResponse status201 [] <| encode (encodeOrderRecord saved)
    ["api", "market", "focus"] -> do
      body <- strictRequestBody request
      case decode body of
        Just (FocusPayload sid mCode) -> do
          market <- resolveRequestMarket deps request
          ok <- requestFocus (depsMarketBroadcast deps) (resolvedMarketId market) sid mCode
          case ok of
            True -> respond <| responseLBS status204 [] LBS.empty
            False ->
              respond
                <| jsonResponse status404 []
                <| encode (object ["error" .= ("Session not found" :: T.Text)])
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid focus payload" :: T.Text)])
    ["api", "market", "pause"] ->
      handleRunningCommand deps False request respond
    ["api", "market", "resume"] ->
      handleRunningCommand deps True request respond
    _ ->
      respond
        <| jsonResponse status404 []
        <| encode (object ["error" .= ("Endpoint not found" :: T.Text)])

handleRunningCommand :: AppDeps -> Bool -> Application
handleRunningCommand deps targetRunning request respond = do
  market <- resolveRequestMarket deps request
  outcome <- setMarketRunning (depsMarketControl deps) market targetRunning
  case outcome of
    Right () -> respond <| responseLBS status204 [] LBS.empty
    Left GuestMarketReadOnly ->
      respond
        <| jsonResponse status403 []
        <| encode (object ["error" .= ("Sign in to pause or resume your market" :: T.Text)])

answerMarketQuery
  :: AppDeps
  -> Request
  -> (Response -> IO ResponseReceived)
  -> (ResolvedMarket -> a -> LBS.ByteString)
  -> (ResolvedMarket -> Either QueryError (IO (Either QueryFailure a)))
  -> IO ResponseReceived
answerMarketQuery deps request respond encodeResult buildQuery = do
  market <- resolveRequestMarket deps request
  outcome <- either (pure . Left . QueryRejected) id (buildQuery market)
  respond <| case outcome of
    Right value -> jsonResponse status200 [] (encodeResult market value)
    Left (QueryRejected err) -> jsonResponse status400 [] (encodeQueryError err)
    Left QueryNotFound ->
      jsonResponse status404 [] (encode (object ["error" .= ("Not found" :: T.Text)]))

queryInt :: T.Text -> Request -> Either QueryError (Maybe Int)
queryInt name request =
  parseOptionalInt name (lookupQueryParam (TE.encodeUtf8 name) request)

resolveRequestMarket :: AppDeps -> Request -> IO ResolvedMarket
resolveRequestMarket deps request = do
  mUser <- resolveAuthUser (depsAuthService deps) request
  resolveMarket (depsMarketAccess deps) (fmap authUserId mUser)

handlePut :: AppDeps -> Application
handlePut deps request respond =
  case pathInfo request of
    ["api", "users", userIdTxt] ->
      case readMaybe (T.unpack userIdTxt) of
        Just uid -> do
          body <- strictRequestBody request
          case decode body of
            Just user -> do
              let target = user {userId = Just uid}
              ok <- updateUser (depsUserService deps) target
              case ok of
                True -> respond <| jsonResponse status200 [] <| encode target
                False ->
                  respond
                    <| jsonResponse status404 []
                    <| encode (object ["error" .= ("User not found" :: T.Text)])
            Nothing ->
              respond
                <| jsonResponse status400 []
                <| encode (object ["error" .= ("Invalid user data" :: T.Text)])
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid user ID" :: T.Text)])
    _ ->
      respond
        <| jsonResponse status404 []
        <| encode (object ["error" .= ("Endpoint not found" :: T.Text)])

handleDelete :: AppDeps -> Application
handleDelete deps request respond =
  case pathInfo request of
    ["api", "users", userIdTxt] ->
      case readMaybe (T.unpack userIdTxt) of
        Just uid -> do
          ok <- deleteUser (depsUserService deps) uid
          case ok of
            True -> respond <| jsonResponse status204 [] <| encode (object [])
            False ->
              respond
                <| jsonResponse status404 []
                <| encode (object ["error" .= ("User not found" :: T.Text)])
        Nothing ->
          respond
            <| jsonResponse status400 []
            <| encode (object ["error" .= ("Invalid user ID" :: T.Text)])
    _ ->
      respond
        <| jsonResponse status404 []
        <| encode (object ["error" .= ("Endpoint not found" :: T.Text)])

handleMarketStream :: AppDeps -> Application
handleMarketStream deps request respond = do
  let mInitialFocus = Just (fromMaybe "ORBX" (lookupQueryParam "focus" request))
      sseHeaders =
        [ (hContentType, "text/event-stream; charset=utf-8")
        , ("Cache-Control", "no-cache, no-transform")
        , ("Connection", "keep-alive")
        , ("X-Accel-Buffering", "no")
        ]
  market <- resolveRequestMarket deps request
  let marketId = resolvedMarketId market
  respond $
    responseStream status200 sseHeaders $ \write flush ->
      withActiveMarket
        (depsMarketSupervisor deps)
        marketId
        ( withSubscription
            (depsMarketBroadcast deps)
            marketId
            mInitialFocus
            (streamMarket write flush)
        )
        `catch` (\(_ :: SomeException) -> pure ())

resolveAuthUser :: AuthService -> Request -> IO (Maybe AuthUser)
resolveAuthUser svc request =
  case extractSessionCookie request of
    Nothing -> pure Nothing
    Just tok -> authenticateToken svc tok

extractSessionCookie :: Request -> Maybe T.Text
extractSessionCookie request = do
  rawHeader <- lookup hCookie (requestHeaders request)
  rawToken <- lookup sessionCookieName (parseCookies rawHeader)
  pure (TE.decodeUtf8 rawToken)

setSessionCookieHeader :: T.Text -> Header
setSessionCookieHeader token =
  ( hSetCookie
  , LBS.toStrict
      $ toLazyByteString
      $ renderSetCookie
        defaultSetCookie
          { setCookieName = sessionCookieName
          , setCookieValue = TE.encodeUtf8 token
          , setCookiePath = Just "/"
          , setCookieHttpOnly = True
          , setCookieSameSite = Just sameSiteLax
          }
  )

clearSessionCookieHeader :: Header
clearSessionCookieHeader =
  ( hSetCookie
  , LBS.toStrict
      $ toLazyByteString
      $ renderSetCookie
        defaultSetCookie
          { setCookieName = sessionCookieName
          , setCookieValue = ""
          , setCookiePath = Just "/"
          , setCookieMaxAge = Just 0
          , setCookieHttpOnly = True
          , setCookieSameSite = Just sameSiteLax
          }
  )

lookupQueryParam :: ByteString -> Request -> Maybe T.Text
lookupQueryParam key request =
  case lookup key (queryString request) of
    Just (Just val) | not (T.null decoded) -> Just decoded
      where
        decoded = TE.decodeUtf8 val
    _ -> Nothing

isSafeRelativePath :: [T.Text] -> Bool
isSafeRelativePath segments =
  not (null segments) && all validSegment segments
  where
    validSegment seg =
      not (T.null seg)
        && seg /= "."
        && seg /= ".."
        && not (T.isInfixOf "/" seg)
        && not (T.isInfixOf "\\" seg)

staticFile :: FilePath -> ByteString -> FilePath -> Response
staticFile assetsDir contentType fileName =
  responseFile
    status200
    [(hContentType, contentType), ("Access-Control-Allow-Origin", "*")]
    (assetsDir </> fileName)
    Nothing

jsonResponse :: Status -> [Header] -> LBS.ByteString -> Response
jsonResponse status extraHeaders =
  responseLBS
    status
    ( (hContentType, "application/json; charset=utf-8")
        : ("Access-Control-Allow-Origin", "*")
        : extraHeaders
    )
