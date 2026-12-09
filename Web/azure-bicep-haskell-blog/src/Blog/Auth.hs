module Blog.Auth
  ( AuthUser
  , authedUser
  , hashPassword
  , hmacHex
  , makeSessionValue
  , renderClearSetCookie
  , renderSessionSetCookie
  , resolveSession
  , sessionCookieName
  , sessionTtlSeconds
  , verifyPassword
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.KDF.BCrypt qualified as BCrypt
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.Bits (xor, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (toLazyByteString)
import Data.List qualified as L
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Text.Lazy qualified as TL
import Data.Text.Lazy.Encoding qualified as TLE
import Data.Time (UTCTime)
import Data.Time.Clock (secondsToDiffTime)
import Data.Time.Clock.POSIX (utcTimeToPOSIXSeconds)
import Text.Read (readMaybe)
import Web.Cookie
  ( SetCookie
  , defaultSetCookie
  , renderSetCookie
  , sameSiteLax
  , setCookieHttpOnly
  , setCookieMaxAge
  , setCookieName
  , setCookiePath
  , setCookieSameSite
  , setCookieValue
  )

import Blog.User (User (..))

newtype AuthUser = AuthUser User

authedUser :: AuthUser -> User
authedUser (AuthUser u) = u

hashPassword :: Text -> IO Text
hashPassword pw =
  decodeUtf8 <$> (BCrypt.hashPassword 12 (encodeUtf8 pw) :: IO ByteString)

verifyPassword :: Text -> Text -> Bool
verifyPassword pw hash =
  BCrypt.validatePassword (encodeUtf8 pw) (encodeUtf8 hash)

sessionTtlSeconds :: Int
sessionTtlSeconds = 7 * 24 * 60 * 60

makeSessionValue :: ByteString -> Int -> UTCTime -> Text
makeSessionValue secret uid expiry =
  payload <> "." <> hmacHex secret payload
  where
    payload = T.pack (show uid) <> ":" <> T.pack (show (epochOf expiry))

resolveSession
  :: ByteString
  -> UTCTime
  -> (Int -> IO (Maybe User))
  -> Text
  -> IO (Maybe AuthUser)
resolveSession secret now lookupUser cookieVal =
  case verifySessionValue secret now cookieVal of
    Nothing  -> pure Nothing
    Just uid -> fmap (fmap AuthUser) (lookupUser uid)

verifySessionValue :: ByteString -> UTCTime -> Text -> Maybe Int
verifySessionValue secret now cookieVal = do
  (payload, sig) <- splitLast '.' cookieVal
  checkSig payload sig
  where
    checkSig payload sig
      | hmacHex secret payload `constEqText` sig = parsePayload payload
      | otherwise = Nothing
    parsePayload payload = do
      (uidT, expT) <- splitLast ':' payload
      uid <- readMaybe (T.unpack uidT)
      exp' <- readMaybe (T.unpack expT) :: Maybe Integer
      checkExpiry uid exp'
    checkExpiry uid exp'
      | exp' > epochOf now = Just uid
      | otherwise = Nothing

sessionCookieName :: ByteString
sessionCookieName = "blogsession"

renderSessionSetCookie :: Text -> TL.Text
renderSessionSetCookie val =
  renderCookieText
    (baseCookie (encodeUtf8 val))
      { setCookieMaxAge = Just (secondsToDiffTime (fromIntegral sessionTtlSeconds))
      }

renderClearSetCookie :: TL.Text
renderClearSetCookie =
  renderCookieText
    (baseCookie "")
      { setCookieMaxAge = Just (secondsToDiffTime 0)
      }

baseCookie :: ByteString -> SetCookie
baseCookie value =
  defaultSetCookie
    { setCookieName = sessionCookieName
    , setCookieValue = value
    , setCookiePath = Just "/"
    , setCookieHttpOnly = True
    , setCookieSameSite = Just sameSiteLax
    }

renderCookieText :: SetCookie -> TL.Text
renderCookieText = TLE.decodeUtf8 . toLazyByteString . renderSetCookie

hmacHex :: ByteString -> Text -> Text
hmacHex key payload = T.pack (show (hmacGetDigest mac))
  where
    mac :: HMAC SHA256
    mac = hmac key (encodeUtf8 payload)

epochOf :: UTCTime -> Integer
epochOf = floor . utcTimeToPOSIXSeconds

splitLast :: Char -> Text -> Maybe (Text, Text)
splitLast c t = case T.breakOnEnd (T.singleton c) t of
  (pre, post)
    | T.null pre -> Nothing
    | otherwise -> Just (T.dropEnd 1 pre, post)

constEqText :: Text -> Text -> Bool
constEqText a b =
  BS.length xs == BS.length ys
    && L.foldl' (\acc i -> acc .|. xor (BS.index xs i) (BS.index ys i)) 0 [0 .. BS.length xs - 1]
      == 0
  where
    xs = encodeUtf8 a
    ys = encodeUtf8 b
