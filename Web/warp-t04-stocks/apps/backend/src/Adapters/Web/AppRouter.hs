{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.AppRouter
  ( AppDeps (..)
  , app
  ) where

import Adapters.Web.JsonCodec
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
  )

import Application.AuthService (AuthService (..))
import Application.OrderService (OrderService (..))
import Application.UserService (UserService (..))

import Control.Applicative ((<|>))
import Control.Concurrent.STM
  ( atomically
  , check
  , readTQueue
  , readTVar
  , readTVarIO
  , registerDelay
  , tryReadTQueue
  , writeTVar
  )
import Control.Exception (SomeException, catch)

import Data.Aeson (decode, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Builder (Builder, toLazyByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)

import Domain.Auth (AuthError (..), AuthUser (..))
import Domain.MarketTypes (TickDelta (..), tickMs, ticksPerSecond)
import Domain.Simulation (MarketState, focusStock, stepMarket)
import Domain.UserModel (User (..))

import Flow ((<|))

import GHC.Clock (getMonotonicTimeNSec)

import Infrastructure.Market.SessionEngine
  ( SessionCommand (..)
  , SessionRegistry
  , TabSession (..)
  , lookupStockHistory
  , sendSessionCommand
  , withTabSession
  )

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
  , status404
  , status409
  )
import Network.HTTP.Types.Header (hContentType, hCookie, hSetCookie)
import Network.Wai
  ( Application
  , Request (..)
  , Response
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
  , depsSessionRegistry :: !SessionRegistry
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
    ["api", "stocks", codeTxt, "history"] -> do
      let mSid = lookupQueryParam "sessionId" request
      mStock <- lookupStockHistory (depsSessionRegistry deps) mSid codeTxt
      case mStock of
        Just st -> respond <| jsonResponse status200 [] <| encode (encodeStockHistory st)
        Nothing ->
          respond
            <| jsonResponse status404 []
            <| encode (object ["error" .= ("Stock not found" :: T.Text)])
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
          ok <- sendSessionCommand (depsSessionRegistry deps) sid (CmdFocus mCode)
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
  body <- strictRequestBody request
  case decode body of
    Just (SessionIdPayload sid) -> do
      ok <- sendSessionCommand (depsSessionRegistry deps) sid (CmdSetRunning targetRunning)
      case ok of
        True -> respond <| responseLBS status204 [] LBS.empty
        False ->
          respond
            <| jsonResponse status404 []
            <| encode (object ["error" .= ("Session not found" :: T.Text)])
    Nothing ->
      respond
        <| jsonResponse status400 []
        <| encode (object ["error" .= ("Invalid session payload" :: T.Text)])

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

data LoopEvent
  = EventCommand !SessionCommand
  | EventTickDue

handleMarketStream :: AppDeps -> Application
handleMarketStream deps request respond = do
  let mInitialFocus = Just (fromMaybe "ORBX" (lookupQueryParam "focus" request))
      sseHeaders =
        [ (hContentType, "text/event-stream; charset=utf-8")
        , ("Cache-Control", "no-cache, no-transform")
        , ("Connection", "keep-alive")
        , ("X-Accel-Buffering", "no")
        ]
  respond $
    responseStream status200 sseHeaders $ \write flush ->
      withTabSession (depsSessionRegistry deps) mInitialFocus $ \sess ->
        ( do
            st0 <- readTVarIO (tabStateVar sess)
            write (encodeInitEvent (tabSessionId sess) True st0)
            flush
            streamLoop write flush sess True st0 0.0 0
        )
          `catch` (\(_ :: SomeException) -> pure ())

streamLoop
  :: (Builder -> IO ())
  -> IO ()
  -> TabSession
  -> Bool
  -> MarketState
  -> Double
  -> Int
  -> IO ()
streamLoop write flush sess isRunning st spentMs tickCounter = do
  event <- waitNextEvent sess isRunning
  case event of
    EventCommand cmd -> do
      (running1, st1) <- applyCommand write flush sess isRunning st cmd
      drainPendingCommands write flush sess running1 st1 spentMs tickCounter
    EventTickDue -> do
      t0 <- getMonotonicTimeNSec
      let (st1, delta) = stepMarket st
      atomically (writeTVar (tabStateVar sess) st1)
      t1 <- getMonotonicTimeNSec
      let elapsedMs = elapsedMillis t0 t1
          spent1 = spentMs + elapsedMs
          count1 = tickCounter + 1
          (avgMs, nextSpent, nextCount) =
            case deltaPulse delta of
              Just _ -> (spent1 / fromIntegral (max 1 ticksPerSecond), 0.0, 0)
              Nothing -> (spent1 / fromIntegral (max 1 count1), spent1, count1)
      write (encodeTickEvent avgMs delta)
      flush
      streamLoop write flush sess isRunning st1 nextSpent nextCount

drainPendingCommands
  :: (Builder -> IO ())
  -> IO ()
  -> TabSession
  -> Bool
  -> MarketState
  -> Double
  -> Int
  -> IO ()
drainPendingCommands write flush sess isRunning st spentMs tickCounter = do
  mCmd <- atomically (tryReadTQueue (tabCommandQueue sess))
  case mCmd of
    Nothing -> streamLoop write flush sess isRunning st spentMs tickCounter
    Just cmd -> do
      (running1, st1) <- applyCommand write flush sess isRunning st cmd
      drainPendingCommands write flush sess running1 st1 spentMs tickCounter

applyCommand
  :: (Builder -> IO ())
  -> IO ()
  -> TabSession
  -> Bool
  -> MarketState
  -> SessionCommand
  -> IO (Bool, MarketState)
applyCommand write flush sess isRunning st cmd =
  case cmd of
    CmdFocus mCode -> do
      let st1 = focusStock mCode st
      atomically (writeTVar (tabStateVar sess) st1)
      write (encodeFocusEvent st1)
      flush
      pure (isRunning, st1)
    CmdSetRunning nextRunning -> do
      write (encodeRunningEvent nextRunning)
      flush
      pure (nextRunning, st)

waitNextEvent :: TabSession -> Bool -> IO LoopEvent
waitNextEvent sess isRunning =
  case isRunning of
    False -> EventCommand <$> atomically (readTQueue (tabCommandQueue sess))
    True -> do
      delayVar <- registerDelay (tickMs * 1000)
      atomically $
        (EventCommand <$> readTQueue (tabCommandQueue sess))
          <|> (readTVar delayVar >>= check >> pure EventTickDue)

elapsedMillis :: Word64 -> Word64 -> Double
elapsedMillis startNs endNs
  | endNs >= startNs = fromIntegral (endNs - startNs) / 1000000.0
  | otherwise = 0.0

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
