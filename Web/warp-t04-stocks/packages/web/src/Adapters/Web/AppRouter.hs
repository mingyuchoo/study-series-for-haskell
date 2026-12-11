{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.AppRouter
  ( AppDeps (..)
  , app
  ) where

import Adapters.Web.Http
  ( errorResponse
  , isSafeRelativePath
  , jsonResponse
  , lookupQueryParam
  , noContent
  , staticFile
  )
import Adapters.Web.JsonCodec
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
  , encodeTrades
  , encodeUser
  , encodeUsers
  )
import Adapters.Web.MarketStream (streamMarket)
import Adapters.Web.SessionCookie
  ( clearSessionCookie
  , readSessionCookie
  , setSessionCookie
  )

import Application.Identity.Authentication (AuthService (..))
import Application.Identity.UserManagement (UserService (..))
import Application.Market.Access (MarketAccessService (..), ResolvedMarket (..))
import Application.Market.Control (MarketControlService (..))
import Application.Market.Query (CandleRequest (..), MarketQueryService (..))
import Application.Market.Roles (MarketViewing (..))
import Application.Trading.OrderDesk (OrderService (..))

import Control.Exception (SomeException, catch)

import Data.Aeson (decode, encode, object, (.=))
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

import Domain.Identity.Credentials (AuthError (..), AuthUser (..), SessionToken)
import Domain.Identity.User (User (..))
import Domain.Market.Access (AccessError (..))
import Domain.Market.Query (QueryError, QueryFailure (..), parseOptionalInt)
import Domain.Market.Types (MarketActivity (..))
import Domain.SharedKernel (UserId (..))

import Network.HTTP.Types
  ( Status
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
import Network.HTTP.Types.Header (hContentType)
import Network.Wai
  ( Application
  , Request (..)
  , Response
  , ResponseReceived
  , responseStream
  , strictRequestBody
  )

import System.FilePath (joinPath)

import Text.Read (readMaybe)

data AppDeps = AppDeps
  { depsAssetsDir :: !FilePath
  , depsUserService :: !UserService
  , depsAuthService :: !AuthService
  , depsOrderService :: !OrderService
  , depsMarketAccess :: !MarketAccessService
  , depsMarketControl :: !MarketControlService
  , depsMarketQuery :: !MarketQueryService
  , depsMarketViewing :: !MarketViewing
  }

type Responder = Response -> IO ResponseReceived

defaultFocus :: T.Text
defaultFocus = "ORBX"

app :: AppDeps -> Application
app deps request respond =
  case requestMethod request of
    method
      | method == methodGet -> handleGet deps request respond
      | method == methodPost -> handlePost deps request respond
      | method == methodPut -> handlePut deps request respond
      | method == methodDelete -> handleDelete deps request respond
      | otherwise -> respond (errorResponse status404 "Method not supported")

handleGet :: AppDeps -> Application
handleGet deps request respond =
  case pathInfo request of
    ["api", "users"] -> do
      users <- getUsers (depsUserService deps)
      respond (jsonResponse status200 [] (encodeUsers users))
    ["api", "users", rawId] ->
      withUserId rawId respond $ \target -> do
        found <- getUser (depsUserService deps) target
        respond $
          maybe
            (errorResponse status404 "User not found")
            (jsonResponse status200 [] . encodeUser)
            found
    ["api", "auth", "me"] -> do
      current <- resolveAuthUser deps request
      respond $ case current of
        Just user -> jsonResponse status200 [] (encode (object ["user" .= encodeAuthUser user]))
        Nothing -> jsonResponse status401 [] (encode (encodeAuthError Unauthorized))
    ["api", "orders"] -> do
      trader <- resolveUserId deps request
      orders <- listOrders (depsOrderService deps) trader
      respond (jsonResponse status200 [] (encode (map encodeOrderRecord orders)))
    ["api", "market", "stream"] -> handleMarketStream deps request respond
    ["api", "market", "snapshot"] ->
      answerMarketQuery
        deps
        request
        respond
        (\market -> encodeMarketSnapshot (resolvedMarketId market) (resolvedOwner market))
        (Right . fetchSnapshot (depsMarketQuery deps) . resolvedMarketId)
    ["api", "market", "pulses"] ->
      answerMarketQuery deps request respond (const encodePulses) $ \market -> do
        session <- queryInt "session" request
        limit <- queryInt "limit" request
        pure (fetchPulses (depsMarketQuery deps) (resolvedMarketId market) session limit)
    ["api", "market", "sessions"] ->
      answerMarketQuery deps request respond (const encodeSessions) $ \market ->
        Right (fetchSessions (depsMarketQuery deps) (resolvedMarketId market))
    ["api", "stocks", code, "history"] ->
      answerMarketQuery deps request respond (const encodeStockHistory) $ \market ->
        Right (fetchStockHistory (depsMarketQuery deps) (resolvedMarketId market) code)
    ["api", "stocks", code, "candles"] ->
      answerMarketQuery deps request respond (const encodeCandles) $ \market -> do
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
      answerMarketQuery deps request respond (const encodeTrades) $ \market -> do
        before <- queryInt "before" request
        limit <- queryInt "limit" request
        pure (fetchTrades (depsMarketQuery deps) (resolvedMarketId market) code before limit)
    ["api", "stocks", code, "focus"] ->
      answerMarketQuery deps request respond (const encodeFocusView) $ \market ->
        Right (fetchFocus (depsMarketQuery deps) (resolvedMarketId market) code)
    ["styles.css"] -> respond (asset "text/css; charset=utf-8" "styles.css")
    ["elm.js"] -> respond (asset javascript "elm.js")
    "js" : rest
      | isSafeRelativePath rest ->
          respond (asset javascript (joinPath ("js" : map T.unpack rest)))
    _ -> respond (asset "text/html; charset=utf-8" "index.html")
  where
    asset = staticFile (depsAssetsDir deps)
    javascript = "application/javascript; charset=utf-8"

handlePost :: AppDeps -> Application
handlePost deps request respond =
  case pathInfo request of
    ["api", "users"] -> do
      body <- strictRequestBody request
      case decodeUser body of
        Nothing -> respond (errorResponse status400 "Invalid user data")
        Just user -> do
          created <- createUser (depsUserService deps) user
          respond (jsonResponse status201 [] (encodeUser created))
    ["api", "auth", "register"] -> do
      body <- strictRequestBody request
      case decodeRegisterInput body of
        Nothing -> respond (errorResponse status400 "Invalid registration payload")
        Just input -> registerUser (depsAuthService deps) input >>= respond . authOutcome status201
    ["api", "auth", "login"] -> do
      body <- strictRequestBody request
      case decodeLoginInput body of
        Nothing -> respond (errorResponse status400 "Invalid login payload")
        Just input -> loginUser (depsAuthService deps) input >>= respond . authOutcome status200
    ["api", "auth", "logout"] -> do
      for_ (readSessionCookie request) (logoutToken (depsAuthService deps))
      respond (noContent [clearSessionCookie])
    ["api", "orders"] -> do
      trader <- resolveUserId deps request
      body <- strictRequestBody request
      case decodeOrderRequest body of
        Nothing -> respond (errorResponse status400 "Invalid order payload")
        Just orderRequest -> do
          outcome <- placeOrder (depsOrderService deps) trader orderRequest
          respond $ case outcome of
            Left err -> jsonResponse status400 [] (encode (encodeOrderError err))
            Right saved -> jsonResponse status201 [] (encode (encodeOrderRecord saved))
    ["api", "market", "focus"] -> do
      body <- strictRequestBody request
      case decode body of
        Nothing -> respond (errorResponse status400 "Invalid focus payload")
        Just (FocusPayload viewer code) -> do
          market <- resolveRequestMarket deps request
          refocused <- refocusViewer (depsMarketViewing deps) (resolvedMarketId market) viewer code
          respond $ case refocused of
            True -> noContent []
            False -> errorResponse status404 "Session not found"
    ["api", "market", "pause"] -> handleActivityCommand deps Paused request respond
    ["api", "market", "resume"] -> handleActivityCommand deps Running request respond
    _ -> respond (errorResponse status404 "Endpoint not found")

authOutcome :: Status -> Either AuthError (AuthUser, SessionToken) -> Response
authOutcome successStatus outcome =
  case outcome of
    Right (user, token) ->
      jsonResponse
        successStatus
        [setSessionCookie token]
        (encode (object ["user" .= encodeAuthUser user]))
    Left err -> jsonResponse (authErrorStatus err) [] (encode (encodeAuthError err))

authErrorStatus :: AuthError -> Status
authErrorStatus DuplicateEmail = status409
authErrorStatus InvalidCredentials = status401
authErrorStatus _ = status400

handlePut :: AppDeps -> Application
handlePut deps request respond =
  case pathInfo request of
    ["api", "users", rawId] ->
      withUserId rawId respond $ \target -> do
        body <- strictRequestBody request
        case decodeUser body of
          Nothing -> respond (errorResponse status400 "Invalid user data")
          Just user -> do
            let renamed = user {userId = Just target}
            updated <- updateUser (depsUserService deps) renamed
            respond $ case updated of
              True -> jsonResponse status200 [] (encodeUser renamed)
              False -> errorResponse status404 "User not found"
    _ -> respond (errorResponse status404 "Endpoint not found")

handleDelete :: AppDeps -> Application
handleDelete deps request respond =
  case pathInfo request of
    ["api", "users", rawId] ->
      withUserId rawId respond $ \target -> do
        deleted <- deleteUser (depsUserService deps) target
        respond $ case deleted of
          True -> jsonResponse status204 [] (encode (object []))
          False -> errorResponse status404 "User not found"
    _ -> respond (errorResponse status404 "Endpoint not found")

withUserId
  :: T.Text -> Responder -> (UserId -> IO ResponseReceived) -> IO ResponseReceived
withUserId rawId respond useId =
  maybe
    (respond (errorResponse status400 "Invalid user ID"))
    (useId . UserId)
    (readMaybe (T.unpack rawId))

handleActivityCommand :: AppDeps -> MarketActivity -> Application
handleActivityCommand deps activity request respond = do
  market <- resolveRequestMarket deps request
  outcome <- setMarketActivity (depsMarketControl deps) market activity
  respond $ case outcome of
    Right () -> noContent []
    Left GuestMarketReadOnly -> errorResponse status403 "Sign in to pause or resume your market"

answerMarketQuery
  :: AppDeps
  -> Request
  -> Responder
  -> (ResolvedMarket -> a -> LBS.ByteString)
  -> (ResolvedMarket -> Either QueryError (IO (Either QueryFailure a)))
  -> IO ResponseReceived
answerMarketQuery deps request respond encodeResult buildQuery = do
  market <- resolveRequestMarket deps request
  outcome <- either (pure . Left . QueryRejected) id (buildQuery market)
  respond $ case outcome of
    Right value -> jsonResponse status200 [] (encodeResult market value)
    Left (QueryRejected err) -> jsonResponse status400 [] (encodeQueryError err)
    Left QueryNotFound -> errorResponse status404 "Not found"

queryInt :: T.Text -> Request -> Either QueryError (Maybe Int)
queryInt name request =
  parseOptionalInt name (lookupQueryParam (TE.encodeUtf8 name) request)

handleMarketStream :: AppDeps -> Application
handleMarketStream deps request respond = do
  market <- resolveRequestMarket deps request
  let focus = Just (fromMaybe defaultFocus (lookupQueryParam "focus" request))
      sseHeaders =
        [ (hContentType, "text/event-stream; charset=utf-8")
        , ("Cache-Control", "no-cache, no-transform")
        , ("Connection", "keep-alive")
        , ("X-Accel-Buffering", "no")
        ]
  respond $
    responseStream status200 sseHeaders $ \write flush ->
      watchMarket
        (depsMarketViewing deps)
        (resolvedMarketId market)
        focus
        (streamMarket write flush)
        `catch` \(_ :: SomeException) -> pure ()

resolveRequestMarket :: AppDeps -> Request -> IO ResolvedMarket
resolveRequestMarket deps request =
  resolveUserId deps request >>= resolveMarket (depsMarketAccess deps)

resolveUserId :: AppDeps -> Request -> IO (Maybe UserId)
resolveUserId deps request = fmap authUserId <$> resolveAuthUser deps request

resolveAuthUser :: AppDeps -> Request -> IO (Maybe AuthUser)
resolveAuthUser deps request =
  maybe
    (pure Nothing)
    (authenticateToken (depsAuthService deps))
    (readSessionCookie request)
