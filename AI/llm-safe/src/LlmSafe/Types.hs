{-# LANGUAGE DerivingStrategies         #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}

module LlmSafe.Types
  ( Confidence (..)
  , LlmConfig (..)
  , LlmError (..)
  , LlmResponse (..)
  , Verified
  , defaultConfig
  , mkVerified
  , renderLlmError
  , unVerified
  ) where

import Data.Maybe (fromMaybe)
import System.Environment (lookupEnv)

data LlmResponse a = LlmResponse
  { rawContent :: a
  , confidence :: Confidence
  , modelId    :: String
  , promptHash :: String
  }
  deriving stock (Eq, Show)

data Confidence = Low | Medium | High
  deriving stock (Eq, Ord, Show)

newtype Verified a = Verified a
  deriving stock (Eq, Show)
  deriving newtype (Ord)

unVerified :: Verified a -> a
unVerified (Verified a) = a

mkVerified :: a -> Verified a
mkVerified = Verified

data LlmError = VerificationFailed String
              | ConsensusNotReached String
              | ParseError String
              | RetryExhausted Int
              | LowConfidence Confidence
  deriving stock (Eq, Show)

renderLlmError :: LlmError -> String
renderLlmError (VerificationFailed msg)  = "검증 실패: " <> msg
renderLlmError (ConsensusNotReached msg) = "합의 실패: " <> msg
renderLlmError (ParseError msg)          = "파싱 오류: " <> msg
renderLlmError (RetryExhausted n)        = "재시도 초과: " <> show n <> "회"
renderLlmError (LowConfidence c)         = "신뢰도 부족: " <> show c

data LlmConfig = LlmConfig
  { configModelId        :: String
  , configMaxRetries     :: Int
  , configMinConfidence  :: Confidence
  , configEndpoint       :: String
  , configApiKey         :: String
  , configApiVersion     :: String
  , configConsensusCount :: Int
  }
  deriving stock (Eq, Show)

defaultConfig :: IO LlmConfig
defaultConfig = do
  endpoint <- require "AZURE_OPENAI_ENDPOINT"
  apiKey <- require "AZURE_OPENAI_API_KEY"
  model <- getWithDefault "AZURE_OPENAI_DEPLOYMENT" "gpt-5-mini"
  apiVersion <- getWithDefault "AZURE_OPENAI_API_VERSION" "2024-12-01-preview"
  consensusCount <- getIntWithDefault "LLM_CONSENSUS_COUNT" 3
  pure
    LlmConfig
      { configModelId = model
      , configMaxRetries = 3
      , configMinConfidence = Medium
      , configEndpoint = endpoint
      , configApiKey = apiKey
      , configApiVersion = apiVersion
      , configConsensusCount = consensusCount
      }
  where
    require name = do
      mval <- lookupEnv name
      case mval of
        Just v  -> pure v
        Nothing -> ioError $ userError $ "환경 변수가 설정되지 않았습니다: " <> name
    getWithDefault name def = do
      mval <- lookupEnv name
      pure $ fromMaybe def mval
    getIntWithDefault name def = do
      mval <- lookupEnv name
      pure $ maybe def read mval
