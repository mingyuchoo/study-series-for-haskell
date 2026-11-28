module Blog.Config
  ( AppConfig (..)
  , loadConfig
  ) where

import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BS8
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import System.Environment (lookupEnv)
import Text.Read (readMaybe)

data AppConfig = AppConfig
  { configPort        :: Int
  , configDatabaseUrl :: ByteString
  , configSecretKey   :: ByteString
  , configInsecureKey :: Bool
  , configAcs         :: Maybe (Text, Text)
  }

loadConfig :: IO (Either String AppConfig)
loadConfig = do
  mPort <- lookupEnv "PORT"
  mUrl <- lookupEnv "DATABASE_URL"
  mKey <- lookupEnv "PREVIEW_SECRET"
  mAllowInsecure <- lookupEnv "ALLOW_INSECURE_SECRET"
  mAcsConn <- lookupEnv "ACS_CONNECTION_STRING"
  mAcsSender <- lookupEnv "ACS_SENDER_ADDRESS"
  let port = fromMaybe 8080 (mPort >>= readMaybe)
      allowInsecure = maybe False truthy mAllowInsecure
      acs = (,) <$> (T.pack <$> mAcsConn) <*> (T.pack <$> mAcsSender)
      mkCfg key insecure url = AppConfig port (BS8.pack url) key insecure acs
  pure $ case mUrl of
    Nothing -> Left "환경 변수 DATABASE_URL이 설정되지 않았습니다."
    Just url -> case mKey of
      Just k -> Right (mkCfg (BS8.pack k) False url)
      Nothing
        | allowInsecure -> Right (mkCfg "dev-insecure-secret-key" True url)
        | otherwise ->
            Left
              "PREVIEW_SECRET 미설정: 운영 배포는 서명 마스터 키 PREVIEW_SECRET 를 반드시 설정하세요. \
              \로컬 개발이라면 ALLOW_INSECURE_SECRET=1 로 개발용 기본키 사용을 명시적으로 허용해야 합니다."
  where
    truthy s = T.toLower (T.strip (T.pack s)) `elem` ["1", "true", "yes", "on"]
