module Luck.Auth
    ( genVerificationCode
    , hashPassword
    , issueToken
    , jwtSettingsFromSecret
    , verifyPassword
    ) where

import           Crypto.BCrypt
    ( hashPasswordUsingPolicy
    , slowerBcryptHashingPolicy
    , validatePassword
    )
import           Crypto.Hash          (SHA256 (..), hashWith)
import           Crypto.Random        (getRandomBytes)
import qualified Data.ByteArray       as BA
import           Data.ByteString      (ByteString)
import qualified Data.ByteString      as BS
import qualified Data.ByteString.Lazy as BL
import           Data.Text            (Text)
import qualified Data.Text            as T
import qualified Data.Text.Encoding   as TE
import           Data.Time            (addUTCTime, getCurrentTime, nominalDay)
import           Luck.Types.Auth      (AuthUser)
import           Servant.Auth.Server
    ( JWTSettings
    , defaultJWTSettings
    , fromSecret
    , makeJWT
    )

genVerificationCode :: IO Text
genVerificationCode = do
  bytes <- getRandomBytes 4 :: IO ByteString
  let n = BS.foldl' (\acc w -> acc * 256 + fromIntegral w) (0 :: Int) bytes
  pure (T.justifyRight 6 '0' (T.pack (show (n `mod` 1000000))))

hashPassword :: Text -> IO (Maybe Text)
hashPassword pw = do
  mh <- hashPasswordUsingPolicy slowerBcryptHashingPolicy (TE.encodeUtf8 pw)
  pure (TE.decodeUtf8 <$> mh)

verifyPassword :: Text -> Text -> Bool
verifyPassword pw stored =
  validatePassword (TE.encodeUtf8 stored) (TE.encodeUtf8 pw)

jwtSettingsFromSecret :: ByteString -> JWTSettings
jwtSettingsFromSecret secret =
  defaultJWTSettings (fromSecret key)
  where
    key = BA.convert (hashWith SHA256 secret)

issueToken :: JWTSettings -> AuthUser -> IO (Maybe Text)
issueToken jwtCfg user = do
  now <- getCurrentTime
  let expiry = addUTCTime (7 * nominalDay) now
  eTok <- makeJWT user jwtCfg (Just expiry)
  pure $ case eTok of
    Left _   -> Nothing
    Right bs -> Just (TE.decodeUtf8 (BL.toStrict bs))
