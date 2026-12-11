{-# LANGUAGE OverloadedStrings #-}

module Adapters.Web.SessionCookie
  ( clearSessionCookie
  , readSessionCookie
  , setSessionCookie
  ) where

import Data.ByteString (ByteString)
import Data.ByteString.Builder (toLazyByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Text.Encoding qualified as TE

import Domain.Identity.Credentials (SessionToken (..))

import Network.HTTP.Types (Header)
import Network.HTTP.Types.Header (hCookie, hSetCookie)
import Network.Wai (Request (..))

import Web.Cookie
  ( SetCookie (..)
  , defaultSetCookie
  , parseCookies
  , renderSetCookie
  , sameSiteLax
  )

sessionCookieName :: ByteString
sessionCookieName = "warp_session"

readSessionCookie :: Request -> Maybe SessionToken
readSessionCookie request = do
  rawHeader <- lookup hCookie (requestHeaders request)
  rawToken <- lookup sessionCookieName (parseCookies rawHeader)
  pure (SessionToken (TE.decodeUtf8 rawToken))

setSessionCookie :: SessionToken -> Header
setSessionCookie token =
  sessionCookieHeader baseCookie {setCookieValue = TE.encodeUtf8 (sessionTokenText token)}

clearSessionCookie :: Header
clearSessionCookie = sessionCookieHeader baseCookie {setCookieValue = "", setCookieMaxAge = Just 0}

baseCookie :: SetCookie
baseCookie =
  defaultSetCookie
    { setCookieName = sessionCookieName
    , setCookiePath = Just "/"
    , setCookieHttpOnly = True
    , setCookieSameSite = Just sameSiteLax
    }

sessionCookieHeader :: SetCookie -> Header
sessionCookieHeader cookie =
  (hSetCookie, LBS.toStrict (toLazyByteString (renderSetCookie cookie)))
