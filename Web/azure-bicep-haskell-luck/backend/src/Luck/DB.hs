{-# LANGUAGE TemplateHaskell #-}

module Luck.DB
    ( initSchema
    , newConnPool
    , withConn
    ) where

import           Data.ByteString                  (ByteString)
import           Data.FileEmbed                   (embedFile)
import           Data.Pool
    ( Pool
    , defaultPoolConfig
    , newPool
    , withResource
    )
import           Database.PostgreSQL.Simple
import           Database.PostgreSQL.Simple.Types (Query (..))

newConnPool :: ByteString -> IO (Pool Connection)
newConnPool url =
  newPool (defaultPoolConfig (connectPostgreSQL url) close 60 10)

withConn :: Pool Connection -> (Connection -> IO a) -> IO a
withConn = withResource

initSchema :: Pool Connection -> IO ()
initSchema pool = withConn pool $ \c -> mapM_ (execute_ c) migrations

migrations :: [Query]
migrations =
  [ Query $(embedFile "migrations/0001_init.sql")
  , Query $(embedFile "migrations/0002_admin_and_checklist.sql")
  , Query $(embedFile "migrations/0003_signup_verification.sql")
  , Query $(embedFile "migrations/0004_user_theme.sql")
  , Query $(embedFile "migrations/0005_verification_attempts.sql")
  ]
