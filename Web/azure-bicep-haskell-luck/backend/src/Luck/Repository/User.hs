{-# LANGUAGE QuasiQuotes #-}

module Luck.Repository.User
    ( UserRow (..)
    , getUserByEmail
    , getUserById
    , insertUser
    , promoteAdmins
    , updateProfile
    , userIsAdmin
    ) where

import           Control.Exception                  (try)
import           Control.Monad                      (unless)
import           Data.Pool                          (Pool)
import           Data.Text                          (Text)
import           Data.Time                          (UTCTime)
import           Data.UUID                          (UUID)
import           Database.PostgreSQL.Simple
import           Database.PostgreSQL.Simple.FromRow (FromRow (..), field)
import           Luck.DB                            (withConn)
import           Luck.Error                         (DomainError (..))

data UserRow = UserRow
  { urId           :: UUID
  , urEmail        :: Text
  , urPasswordHash :: Text
  , urDisplayName  :: Text
  , urBio          :: Text
  , urTimezone     :: Text
  , urIsAdmin      :: Bool
  , urCreatedAt    :: UTCTime
  , urThemeKey     :: Text
  }

instance FromRow UserRow where
  fromRow =
    UserRow
      <$> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field
      <*> field

userColumns :: Query
userColumns =
  "id, email, password_hash, display_name, bio, timezone, is_admin, created_at, theme_key"

insertUser
  :: Pool Connection
  -> UUID
  -> Text
  -> Text
  -> Text
  -> Bool
  -> Bool
  -> IO (Either DomainError UserRow)
insertUser pool uid email pwHash displayName explicitAdmin firstUserFallback =
  withConn pool $ \c -> do
    res <-
      try $
        query
          c
          ( "INSERT INTO users (id, email, password_hash, display_name, is_admin)\
            \ VALUES (?, ?, ?, ?, (? OR (? AND (SELECT COUNT(*) = 0 FROM users))))\
            \ RETURNING " <> userColumns )
          (uid, email, pwHash, displayName, explicitAdmin, firstUserFallback)
    case res of
      Left e
        | sqlState e == "23505" -> pure (Left EmailTaken)
        | otherwise -> pure (Left (InternalError "가입 중 오류가 발생했습니다."))
      Right [row] -> pure (Right row)
      Right _ -> pure (Left (InternalError "가입 처리에 실패했습니다."))

getUserByEmail :: Pool Connection -> Text -> IO (Maybe UserRow)
getUserByEmail pool email = withConn pool $ \c -> do
  rows <-
    query
      c
      ( "SELECT " <> userColumns <> " FROM users WHERE email = ?" )
      (Only email)
  pure (listToMaybe' rows)

userIsAdmin :: Pool Connection -> UUID -> IO Bool
userIsAdmin pool uid = withConn pool $ \c -> do
  rows <- query c "SELECT is_admin FROM users WHERE id = ?" (Only uid)
  pure (maybe False fromOnly (listToMaybe' rows))

getUserById :: Pool Connection -> UUID -> IO (Maybe UserRow)
getUserById pool uid = withConn pool $ \c -> do
  rows <-
    query
      c
      ( "SELECT " <> userColumns <> " FROM users WHERE id = ?" )
      (Only uid)
  pure (listToMaybe' rows)

updateProfile
  :: Pool Connection -> UUID -> Text -> Text -> Text -> Text -> IO (Maybe UserRow)
updateProfile pool uid displayName bio timezone themeKey = withConn pool $ \c -> do
  rows <-
    query
      c
      ( "UPDATE users SET display_name = ?, bio = ?, timezone = ?, theme_key = ?\
        \ WHERE id = ?\
        \ RETURNING " <> userColumns )
      (displayName, bio, timezone, themeKey, uid)
  pure (listToMaybe' rows)

promoteAdmins :: Pool Connection -> [Text] -> IO ()
promoteAdmins pool emails =
  unless (null emails) $
    withConn pool $ \c -> do
      _ <-
        execute
          c
          "UPDATE users SET is_admin = true WHERE lower(email) IN ?"
          (Only (In emails))
      pure ()

listToMaybe' :: [a] -> Maybe a
listToMaybe' []      = Nothing
listToMaybe' (x : _) = Just x
