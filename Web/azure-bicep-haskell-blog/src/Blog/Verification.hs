module Blog.Verification
  ( PendingSignup (..)
  , VerificationStore (..)
  , CodeCheck (..)
  , checkCode
  ) where

import Data.Text (Text)
import Data.Time (UTCTime)

data PendingSignup = PendingSignup
  { pendingEmail        :: Text
  , pendingName         :: Text
  , pendingPasswordHash :: Text
  , pendingCodeHash     :: Text
  , pendingExpiresAt    :: UTCTime
  , pendingAttempts     :: Int
  }
  deriving stock (Show, Eq)

data VerificationStore = VerificationStore
  { storePending  :: PendingSignup -> IO ()
  , getPending    :: Text -> IO (Maybe PendingSignup)
  , bumpAttempts  :: Text -> IO ()
  , deletePending :: Text -> IO ()
  }

data CodeCheck = Valid | Expired | TooManyAttempts | WrongCode
  deriving stock (Eq, Show)

checkCode :: UTCTime -> Int -> Text -> PendingSignup -> CodeCheck
checkCode now maxAttempts enteredHash p
  | pendingExpiresAt p < now = Expired
  | pendingAttempts p >= maxAttempts = TooManyAttempts
  | enteredHash /= pendingCodeHash p = WrongCode
  | otherwise = Valid
