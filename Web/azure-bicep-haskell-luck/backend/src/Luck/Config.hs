module Luck.Config
    ( Config (..)
    , loadConfig
    ) where

import           Data.ByteString       (ByteString)
import qualified Data.ByteString.Char8 as BS
import           Data.Char             (toLower)
import           Data.Text             (Text)
import qualified Data.Text             as T
import           System.Environment    (lookupEnv)
import           System.Exit           (exitFailure)
import           System.IO             (hPutStrLn, stderr)
import           Text.Read             (readMaybe)

data Config = Config
  { cfgDbUrl          :: ByteString
  , cfgJwtSecret      :: ByteString
  , cfgPort           :: Int
  , cfgAllowedOrigins :: [ByteString]
  , cfgAdminEmails    :: [Text]
  , cfgIsProduction   :: Bool
  , cfgAcsConnString  :: ByteString
  , cfgAcsSender      :: Text
  }

loadConfig :: IO Config
loadConfig = do
  isProd <- isProduction
  dbUrl <- requireOrDev isProd "DATABASE_URL" devDbUrl
  secret <- requireOrDev isProd "JWT_SECRET" devSecret
  port <- maybe 8080 id . (>>= readMaybe) <$> lookupEnv "PORT"
  origins <- envList "ALLOWED_ORIGINS"
  admins <- envList "ADMIN_EMAILS"
  acsConn <- maybe "" id <$> lookupEnv "ACS_CONNECTION_STRING"
  acsSender <- maybe "" id <$> lookupEnv "ACS_SENDER_ADDRESS"
  pure
    Config
      { cfgDbUrl = BS.pack dbUrl
      , cfgJwtSecret = BS.pack secret
      , cfgPort = port
      , cfgAllowedOrigins = map (BS.pack . T.unpack) origins
      , cfgAdminEmails = map T.toLower admins
      , cfgIsProduction = isProd
      , cfgAcsConnString = BS.pack acsConn
      , cfgAcsSender = T.pack acsSender
      }
  where
    devDbUrl = "postgresql://luck:luck@localhost:5432/luck"
    devSecret = "dev-only-insecure-secret-change-me-in-production"

isProduction :: IO Bool
isProduction = do
  v <- lookupEnv "APP_ENV"
  pure (fmap (map toLower) v == Just "production")

requireOrDev :: Bool -> String -> String -> IO String
requireOrDev isProd name devDefault = do
  mv <- lookupEnv name
  case mv of
    Just v | not (null v) -> pure v
    _
      | isProd -> do
          hPutStrLn
            stderr
            ("[FATAL] 운영 모드(APP_ENV=production)에서 필수 환경변수 '"
               <> name
               <> "' 가 설정되지 않았습니다. 기동을 중단합니다.")
          exitFailure
      | otherwise -> do
          hPutStrLn
            stderr
            ("[warn] '"
               <> name
               <> "' 미설정 — 개발용 기본값을 사용합니다. 운영 배포 전 반드시 설정하세요.")
          pure devDefault

envList :: String -> IO [Text]
envList name = do
  mv <- lookupEnv name
  pure $ case mv of
    Nothing -> []
    Just s  -> filter (not . T.null) (map T.strip (T.splitOn "," (T.pack s)))
