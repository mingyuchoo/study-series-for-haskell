module Blog.Keys
  ( AppKeys (..)
  , deriveKeys
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BS8

data AppKeys = AppKeys
  { tokenKey   :: ByteString
  , sessionKey :: ByteString
  , verifyKey  :: ByteString
  }

deriveKeys :: ByteString -> AppKeys
deriveKeys master = AppKeys (sub "preview-token") (sub "session-cookie") (sub "email-verify")
  where
    sub :: ByteString -> ByteString
    sub label = BS8.pack (show (hmacGetDigest (hmac master label :: HMAC SHA256)))
