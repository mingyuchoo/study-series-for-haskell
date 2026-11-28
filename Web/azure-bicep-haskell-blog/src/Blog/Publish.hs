{-# LANGUAGE DataKinds      #-}
{-# LANGUAGE KindSignatures #-}

module Blog.Publish
  ( Stage (..)
  , Article
  , articleTitle
  , articleBody
  , mkDraft
  , PostTarget (..)
  , Token (..)
  , signDraft
  , verifyPreviewed
  ) where

import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)

data Stage = Draft | Previewed

data Article (s :: Stage) = Article
  { articleTitle :: Text
  , articleBody  :: Text
  }
  deriving stock (Eq, Show)

mkDraft :: Text -> Text -> Article 'Draft
mkDraft = Article

data PostTarget
                = NewTarget
                | EditTarget Int
  deriving stock (Eq, Show)

targetTag :: PostTarget -> Text
targetTag NewTarget        = "new"
targetTag (EditTarget pid) = "edit:" <> T.pack (show pid)

newtype Token = Token { unToken :: Text }
  deriving stock (Eq, Show)

signDraft :: ByteString -> PostTarget -> Article 'Draft -> Token
signDraft key target (Article title body) =
  Token (T.pack (show (hmacGetDigest mac)))
  where
    mac :: HMAC SHA256
    mac = hmac key (encodeUtf8 (targetTag target <> "\NUL" <> title <> "\NUL" <> body))

verifyPreviewed
  :: ByteString -> PostTarget -> Text -> Text -> Token -> Maybe (Article 'Previewed)
verifyPreviewed key target title body tok
  | signDraft key target (mkDraft title body) == tok = Just (Article title body)
  | otherwise = Nothing
