module Service.AuthService
  where

import Crypto.BCrypt
  ( hashPasswordUsingPolicy
  , slowerBcryptHashingPolicy
  , validatePassword
  )
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf8, encodeUtf8)

hashPassword :: Text -> IO (Maybe Text)
hashPassword password = do
  mHashed <- hashPasswordUsingPolicy slowerBcryptHashingPolicy (encodeUtf8 password)
  return $ fmap decodeUtf8 mHashed

verifyPassword :: Text -> Text -> Bool
verifyPassword password hashedPassword =
  validatePassword (encodeUtf8 hashedPassword) (encodeUtf8 password)
