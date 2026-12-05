{-# LANGUAGE OverloadedStrings #-}

module LlmSafe.Client
  ( callLlm
  , callLlmN
  , callLlmWithRetry
  , mockCallLlm
  ) where

import Control.Concurrent.Async (mapConcurrently)

import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString.Char8 qualified as BS8
import Data.ByteString.Lazy qualified as LBS
import Data.Text qualified as T

import LlmSafe.Types (Confidence (..), LlmConfig (..), LlmError (..), LlmResponse (..))

import Network.HTTP.Client
  ( RequestBody (..)
  , httpLbs
  , method
  , newManager
  , parseRequest
  , requestBody
  , requestHeaders
  , responseBody
  , responseStatus
  )
import Network.HTTP.Client.TLS (tlsManagerSettings)
import Network.HTTP.Types.Status (statusCode)

callLlm :: LlmConfig -> (String -> IO ()) -> String -> IO (LlmResponse String)
callLlm config logger prompt = do
  let url =
        configEndpoint config
          <> "/openai/deployments/"
          <> configModelId config
          <> "/chat/completions?api-version="
          <> configApiVersion config

  logger $ "[LLM 호출] 모델: " <> configModelId config
  logger $ "[LLM 호출] 프롬프트: " <> take 50 prompt <> "..."

  manager <- newManager tlsManagerSettings
  initReq <- parseRequest url

  let reqBody =
        object
          [ "messages"
              .= [ object
                     [ "role" .= ("user" :: String)
                     , "content" .= prompt
                     ]
                 ]
          , "max_completion_tokens" .= (1024 :: Int)
          ]

  let req =
        initReq
          { method = "POST"
          , requestHeaders =
              [ ("Content-Type", "application/json")
              , ("api-key", BS8.pack (configApiKey config))
              ]
          , requestBody = RequestBodyLBS (Aeson.encode reqBody)
          }

  resp <- httpLbs req manager
  let status = statusCode (responseStatus resp)
  let body = responseBody resp

  case status of
    200 ->
      case extractContent body of
        Nothing -> do
          logger "[LLM 에러] 응답 파싱 실패"
          pure
            LlmResponse
              { rawContent = "Error: 응답 파싱 실패"
              , confidence = Low
              , modelId = configModelId config
              , promptHash = show (length prompt)
              }
        Just content -> do
          logger $ "[LLM 응답] " <> take 100 content
          pure
            LlmResponse
              { rawContent = content
              , confidence = High
              , modelId = configModelId config
              , promptHash = show (length prompt)
              }
    _ -> do
      logger $ "[LLM 에러] HTTP " <> show status
      logger $ "[LLM 에러] " <> take 200 (show body)
      pure
        LlmResponse
          { rawContent = "Error: HTTP " <> show status
          , confidence = Low
          , modelId = configModelId config
          , promptHash = show (length prompt)
          }

extractContent :: LBS.ByteString -> Maybe String
extractContent bs = do
  val <- Aeson.decode bs :: Maybe Value
  case val of
    Object obj -> do
      Array choices <- KM.lookup "choices" obj
      let choiceList = foldr (:) [] choices
      case choiceList of
        (Object choice : _) -> do
          Object msg <- KM.lookup "message" choice
          String txt <- KM.lookup "content" msg
          pure (T.unpack txt)
        _ -> Nothing
    _ -> Nothing

callLlmWithRetry
  :: LlmConfig -> (String -> IO ()) -> String -> IO (Either LlmError (LlmResponse String))
callLlmWithRetry config logger prompt = go (configMaxRetries config)
  where
    go 0 = pure $ Left (RetryExhausted (configMaxRetries config))
    go n = do
      response <- callLlm config logger prompt
      checkConfidence n response

    checkConfidence n response
      | confidence response < configMinConfidence config = do
          logger $ "[재시도] 신뢰도 부족, 남은 횟수: " <> show (n - 1)
          go (n - 1)
      | otherwise = pure $ Right response

callLlmN :: LlmConfig -> (String -> IO ()) -> Int -> String -> IO [LlmResponse String]
callLlmN config logger n prompt =
  mapConcurrently runAgent [1 .. n]
  where
    runAgent i =
      let agentLogger msg = logger $ "[에이전트 " <> show i <> "/" <> show n <> "] " <> msg
       in callLlm config agentLogger prompt

mockCallLlm :: Confidence -> String -> String -> LlmResponse String
mockCallLlm conf model content =
  LlmResponse
    { rawContent = content
    , confidence = conf
    , modelId = model
    , promptHash = show (length content)
    }
