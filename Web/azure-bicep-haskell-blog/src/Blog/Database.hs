module Blog.Database
  ( DbPool
  , newDbPool
  , runMigrations
  , postgresStore
  , postgresUserStore
  , postgresVerificationStore
  ) where

import Control.Exception (Exception, catch, throwIO)
import Data.ByteString (ByteString)
import Data.Maybe (listToMaybe)
import Data.Pool (Pool, defaultPoolConfig, newPool, withResource)
import Data.Text (Text)
import Data.Time (UTCTime)
import Database.PostgreSQL.Simple
import Database.PostgreSQL.Simple.ToField (ToField)

import Blog.Post (NewPost (..), Post (..), PostStore (..), PostView (..))
import Blog.User
  ( NewUser (..)
  , Theme
  , User (..)
  , UserError (..)
  , UserStore (..)
  , parseTheme
  , renderTheme
  )
import Blog.Verification (PendingSignup (..), VerificationStore (..))

type DbPool = Pool Connection

newtype DbError = DbError String
  deriving stock (Show)

instance Exception DbError

firstRow :: String -> (r -> a) -> [r] -> IO a
firstRow _ f (r : _) = pure (f r)
firstRow what _ []   = throwIO (DbError (what <> ": RETURNING이 행을 반환하지 않았습니다"))

newDbPool :: ByteString -> IO DbPool
newDbPool connStr =
  newPool (defaultPoolConfig (connectPostgreSQL connStr) close 60 10)

runMigrations :: DbPool -> IO ()
runMigrations pool = withResource pool $ \conn -> do
  _ <- execute_ conn usersMigration
  _ <- execute_ conn usersBioUpgrade
  _ <- execute_ conn usersThemeUpgrade
  _ <- execute_ conn postsMigration
  _ <- execute_ conn postsAuthorUpgrade
  _ <- execute_ conn verificationsMigration
  _ <- execute_ conn postsCreatedAtIndex
  _ <- execute_ conn postsAuthorIndex
  pure ()

usersMigration :: Query
usersMigration =
  "CREATE TABLE IF NOT EXISTS users \
  \( id SERIAL PRIMARY KEY \
  \, email TEXT NOT NULL UNIQUE \
  \, name TEXT NOT NULL \
  \, bio TEXT NOT NULL DEFAULT '' \
  \, password_hash TEXT NOT NULL \
  \, created_at TIMESTAMPTZ NOT NULL DEFAULT now() \
  \)"

usersBioUpgrade :: Query
usersBioUpgrade =
  "ALTER TABLE users ADD COLUMN IF NOT EXISTS bio TEXT NOT NULL DEFAULT ''"

usersThemeUpgrade :: Query
usersThemeUpgrade =
  "ALTER TABLE users ADD COLUMN IF NOT EXISTS theme TEXT NOT NULL DEFAULT 'light'"

verificationsMigration :: Query
verificationsMigration =
  "CREATE TABLE IF NOT EXISTS email_verifications \
  \( email TEXT PRIMARY KEY \
  \, name TEXT NOT NULL \
  \, password_hash TEXT NOT NULL \
  \, code_hash TEXT NOT NULL \
  \, expires_at TIMESTAMPTZ NOT NULL \
  \, attempts INTEGER NOT NULL DEFAULT 0 \
  \)"

postsMigration :: Query
postsMigration =
  "CREATE TABLE IF NOT EXISTS posts \
  \( id SERIAL PRIMARY KEY \
  \, title TEXT NOT NULL \
  \, body TEXT NOT NULL \
  \, author_id INTEGER NOT NULL REFERENCES users(id) \
  \, created_at TIMESTAMPTZ NOT NULL DEFAULT now() \
  \)"

postsCreatedAtIndex :: Query
postsCreatedAtIndex =
  "CREATE INDEX IF NOT EXISTS idx_posts_created_at ON posts (created_at DESC)"

postsAuthorIndex :: Query
postsAuthorIndex =
  "CREATE INDEX IF NOT EXISTS idx_posts_author_id ON posts (author_id)"

postsAuthorUpgrade :: Query
postsAuthorUpgrade =
  "DO $$ \
  \BEGIN \
  \  IF NOT EXISTS ( \
  \    SELECT 1 FROM information_schema.columns \
  \    WHERE table_name = 'posts' AND column_name = 'author_id' \
  \  ) THEN \
  \    TRUNCATE posts; \
  \    ALTER TABLE posts ADD COLUMN author_id INTEGER NOT NULL REFERENCES users(id); \
  \  END IF; \
  \END $$"


postgresStore :: DbPool -> PostStore
postgresStore pool =
  PostStore
    { storeList = listPosts pool
    , storeListByAuthor = listPostsByAuthor pool
    , storeGet = getPost pool
    , storeInsert = insertPost pool
    , storeUpdate = updatePost pool
    , storeDelete = deletePost pool
    }

type PostRow = (Int, Text, Text, UTCTime, Int)

toPost :: PostRow -> Post
toPost (pid, title, body, createdAt, authorId) =
  Post pid title body createdAt authorId

type PostViewRow = (Int, Text, Text, UTCTime, Int, Text)

toPostView :: PostViewRow -> PostView
toPostView (pid, title, body, createdAt, authorId, authorName) =
  PostView (Post pid title body createdAt authorId) authorName

selectColumns :: Query
selectColumns = "p.id, p.title, p.body, p.created_at, p.author_id, u.name"

selectFrom :: Query
selectFrom = " FROM posts p JOIN users u ON u.id = p.author_id "

returningColumns :: Query
returningColumns = "id, title, body, created_at, author_id"

listPosts :: DbPool -> Int -> Int -> IO [PostView]
listPosts pool limit offset = withResource pool $ \conn ->
  map toPostView
    <$> query
      conn
      ( "SELECT "
          <> selectColumns
          <> selectFrom
          <> "ORDER BY p.created_at DESC LIMIT ? OFFSET ?"
      )
      (limit, offset)

listPostsByAuthor :: DbPool -> Int -> IO [PostView]
listPostsByAuthor pool authorId = withResource pool $ \conn ->
  map toPostView
    <$> query
      conn
      ( "SELECT "
          <> selectColumns
          <> selectFrom
          <> "WHERE p.author_id = ? ORDER BY p.created_at DESC"
      )
      (Only authorId)

getPost :: DbPool -> Int -> IO (Maybe PostView)
getPost pool pid = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("SELECT " <> selectColumns <> selectFrom <> "WHERE p.id = ?")
      (Only pid)
  pure (firstPostView rows)

insertPost :: DbPool -> Int -> NewPost -> IO Post
insertPost pool authorId (NewPost title body) = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ( "INSERT INTO posts (title, body, author_id) VALUES (?, ?, ?) RETURNING "
          <> returningColumns
      )
      (title, body, authorId)
  firstRow "INSERT posts" toPost rows

updatePost :: DbPool -> Int -> NewPost -> IO (Maybe Post)
updatePost pool pid (NewPost title body) = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("UPDATE posts SET title = ?, body = ? WHERE id = ? RETURNING " <> returningColumns)
      (title, body, pid)
  pure (firstPost rows)

deletePost :: DbPool -> Int -> IO Bool
deletePost pool pid = withResource pool $ \conn -> do
  n <- execute conn "DELETE FROM posts WHERE id = ?" (Only pid)
  pure (n > 0)

firstPost :: [PostRow] -> Maybe Post
firstPost = fmap toPost . listToMaybe

firstPostView :: [PostViewRow] -> Maybe PostView
firstPostView = fmap toPostView . listToMaybe


postgresUserStore :: DbPool -> UserStore
postgresUserStore pool =
  UserStore
    { userInsert = insertUser pool
    , userByEmail = getUserBy pool "email"
    , userById = getUserBy pool "id"
    , userUpdateProfile = updateUserProfile pool
    , userUpdatePassword = updateUserPassword pool
    , userUpdateTheme = updateUserTheme pool
    }

type UserRow = (Int, Text, Text, Text, Text, UTCTime, Text)

toUser :: UserRow -> User
toUser (uid, email, name, bio, hash, createdAt, theme) =
  User uid email name bio hash createdAt (parseTheme theme)

userColumns :: Query
userColumns = "id, email, name, bio, password_hash, created_at, theme"

insertUser :: DbPool -> NewUser -> IO (Either UserError User)
insertUser pool (NewUser email name hash) = withResource pool $ \conn ->
  insert conn `catch` onSqlError
  where
    insert conn = do
      rows <-
        query
          conn
          ( "INSERT INTO users (email, name, password_hash) VALUES (?, ?, ?) RETURNING "
              <> userColumns
          )
          (email, name, hash)
      Right <$> firstRow "INSERT users" toUser rows

    onSqlError :: SqlError -> IO (Either UserError User)
    onSqlError e
      | sqlState e == "23505" = pure (Left EmailTaken)
      | otherwise = throwIO e

getUserBy :: (ToField a) => DbPool -> Query -> a -> IO (Maybe User)
getUserBy pool column val = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("SELECT " <> userColumns <> " FROM users WHERE " <> column <> " = ?")
      (Only val)
  pure (firstUser rows)

updateUserProfile :: DbPool -> Int -> Text -> Text -> IO (Maybe User)
updateUserProfile pool uid name bio = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("UPDATE users SET name = ?, bio = ? WHERE id = ? RETURNING " <> userColumns)
      (name, bio, uid)
  pure (firstUser rows)

updateUserPassword :: DbPool -> Int -> Text -> IO (Maybe User)
updateUserPassword pool uid hash = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("UPDATE users SET password_hash = ? WHERE id = ? RETURNING " <> userColumns)
      (hash, uid)
  pure (firstUser rows)

updateUserTheme :: DbPool -> Int -> Theme -> IO (Maybe User)
updateUserTheme pool uid theme = withResource pool $ \conn -> do
  rows <-
    query
      conn
      ("UPDATE users SET theme = ? WHERE id = ? RETURNING " <> userColumns)
      (renderTheme theme, uid)
  pure (firstUser rows)

firstUser :: [UserRow] -> Maybe User
firstUser = fmap toUser . listToMaybe


postgresVerificationStore :: DbPool -> VerificationStore
postgresVerificationStore pool =
  VerificationStore
    { storePending = storePendingRow pool
    , getPending = getPendingRow pool
    , bumpAttempts = bumpAttemptsRow pool
    , deletePending = deletePendingRow pool
    }

type VerificationRow = (Text, Text, Text, Text, UTCTime, Int)

toPending :: VerificationRow -> PendingSignup
toPending (email, name, pwHash, codeHash, expiresAt, attempts) =
  PendingSignup email name pwHash codeHash expiresAt attempts

storePendingRow :: DbPool -> PendingSignup -> IO ()
storePendingRow pool (PendingSignup email name pwHash codeHash expiresAt _) =
  withResource pool $ \conn ->
    ()
      <$ execute
        conn
        "INSERT INTO email_verifications (email, name, password_hash, code_hash, expires_at, attempts) \
        \VALUES (?, ?, ?, ?, ?, 0) \
        \ON CONFLICT (email) DO UPDATE SET name = EXCLUDED.name, \
        \password_hash = EXCLUDED.password_hash, code_hash = EXCLUDED.code_hash, \
        \expires_at = EXCLUDED.expires_at, attempts = 0"
        (email, name, pwHash, codeHash, expiresAt)

getPendingRow :: DbPool -> Text -> IO (Maybe PendingSignup)
getPendingRow pool email = withResource pool $ \conn -> do
  rows <-
    query
      conn
      "SELECT email, name, password_hash, code_hash, expires_at, attempts \
      \FROM email_verifications WHERE email = ?"
      (Only email)
  pure (toPending <$> listToMaybe rows)

bumpAttemptsRow :: DbPool -> Text -> IO ()
bumpAttemptsRow pool email = withResource pool $ \conn ->
  ()
    <$ execute
      conn
      "UPDATE email_verifications SET attempts = attempts + 1 WHERE email = ?"
      (Only email)

deletePendingRow :: DbPool -> Text -> IO ()
deletePendingRow pool email = withResource pool $ \conn ->
  () <$ execute conn "DELETE FROM email_verifications WHERE email = ?" (Only email)
