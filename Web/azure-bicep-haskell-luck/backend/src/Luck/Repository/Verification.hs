module Luck.Repository.Verification
    ( VerificationRow (..)
    , consumeVerificationAttempt
    , deleteVerification
    , getVerification
    , upsertVerification
    ) where

import           Data.Pool                          (Pool)
import           Data.Text                          (Text)
import           Data.Time                          (UTCTime)
import           Database.PostgreSQL.Simple
import           Database.PostgreSQL.Simple.FromRow (FromRow (..), field)
import           Luck.DB                            (withConn)

data VerificationRow = VerificationRow
  { vrEmail        :: Text
  , vrPasswordHash :: Text
  , vrDisplayName  :: Text
  , vrCode         :: Text
  , vrExpiresAt    :: UTCTime
  }

instance FromRow VerificationRow where
  fromRow = VerificationRow <$> field <*> field <*> field <*> field <*> field

upsertVerification
  :: Pool Connection
  -> Text
  -> Text
  -> Text
  -> Text
  -> UTCTime
  -> IO ()
upsertVerification pool email pwHash displayName code expiresAt =
  withConn pool $ \c -> do
    _ <-
      execute
        c
        "INSERT INTO signup_verifications (email, password_hash, display_name, code, expires_at)\
        \ VALUES (?, ?, ?, ?, ?)\
        \ ON CONFLICT (email) DO UPDATE SET\
        \   password_hash = EXCLUDED.password_hash,\
        \   display_name  = EXCLUDED.display_name,\
        \   code          = EXCLUDED.code,\
        \   expires_at    = EXCLUDED.expires_at,\
        \   attempts      = 0"
        (email, pwHash, displayName, code, expiresAt)
    pure ()

consumeVerificationAttempt
  :: Pool Connection -> Text -> Int -> IO (Maybe VerificationRow)
consumeVerificationAttempt pool email maxAttempts = withConn pool $ \c -> do
  rows <-
    query
      c
      "UPDATE signup_verifications SET attempts = attempts + 1\
      \ WHERE email = ? AND attempts < ?\
      \ RETURNING email, password_hash, display_name, code, expires_at"
      (email, maxAttempts)
  pure $ case rows of
    (r : _) -> Just r
    []      -> Nothing

getVerification :: Pool Connection -> Text -> IO (Maybe VerificationRow)
getVerification pool email = withConn pool $ \c -> do
  rows <-
    query
      c
      "SELECT email, password_hash, display_name, code, expires_at\
      \ FROM signup_verifications WHERE email = ?"
      (Only email)
  pure $ case rows of
    (r : _) -> Just r
    []      -> Nothing

deleteVerification :: Pool Connection -> Text -> IO ()
deleteVerification pool email = withConn pool $ \c -> do
  _ <- execute c "DELETE FROM signup_verifications WHERE email = ?" (Only email)
  pure ()
