{-# LANGUAGE OverloadedStrings #-}

module LlmSafe.Pipeline
  (
    classifyPopulation
  , formatAnswer

  , consensusPipeline
  , distributionAnalysisPipeline
  , populationPipeline

  , consensusPipelineWith
  , distributionAnalysisPipelineWith
  , populationPipelineWith
  ) where

import LlmSafe.Client (callLlm, callLlmN)
import LlmSafe.Types
  ( LlmConfig (..)
  , LlmError
  , LlmResponse (..)
  , Verified
  , renderLlmError
  , unVerified
  )
import LlmSafe.Verify (parseIntFromText, verifyByConsensus, verifyWith)


classifyPopulation :: Verified Int -> String
classifyPopulation v =
  let n = unVerified v
   in if n > 1000
        then "대도시 (인구 " <> show n <> "만)"
        else
          if n > 100
            then "중도시 (인구 " <> show n <> "만)"
            else "소도시 (인구 " <> show n <> "만)"

formatAnswer :: Verified String -> String
formatAnswer v = "[검증됨] " <> unVerified v


populationPipeline
  :: LlmConfig -> (String -> IO ()) -> String -> IO (Either LlmError String)
populationPipeline config logger =
  populationPipelineWith (callLlm config logger) logger

populationPipelineWith
  :: (String -> IO (LlmResponse String))
  -> (String -> IO ())
  -> String
  -> IO (Either LlmError String)
populationPipelineWith callFn logger cityName = do
  logger "=== 1단계: LLM 호출 (비결정적) ==="
  response <- callFn ("'" <> cityName <> "'의 인구를 만 단위 정수로만 답하세요.")

  logger "=== 2단계: 검증 관문 (비결정적 → 결정적) ==="
  let verified = verifyWith parseIntFromText (> 0) response

  case verified of
    Left err -> do
      logger $ renderLlmError err
      pure $ Left err
    Right v -> do
      logger "=== 3단계: 결정적 처리 ==="
      let result = classifyPopulation v
      logger $ "결과: " <> result
      pure $ Right result

consensusPipeline
  :: LlmConfig -> (String -> IO ()) -> Int -> String -> IO (Either LlmError String)
consensusPipeline config logger =
  consensusPipelineWith (callLlmN config logger) logger

consensusPipelineWith
  :: (Int -> String -> IO [LlmResponse String])
  -> (String -> IO ())
  -> Int
  -> String
  -> IO (Either LlmError String)
consensusPipelineWith callFn logger n cityName = do
  logger $ "=== 합의 기반 파이프라인 (" <> show n <> "회 호출) ==="
  let prompt = "'" <> cityName <> "'의 인구를 만 단위 정수로만 답하세요."
  responses <- callFn n prompt
  let verified = verifyByConsensus parseIntFromText responses
  case verified of
    Left err -> pure $ Left err
    Right v -> pure $ Right (classifyPopulation v)

distributionAnalysisPipeline
  :: LlmConfig -> (String -> IO ()) -> Int -> String -> IO (Either LlmError String)
distributionAnalysisPipeline config logger =
  distributionAnalysisPipelineWith (callLlmN config logger) (callLlm config logger) logger

distributionAnalysisPipelineWith
  :: (Int -> String -> IO [LlmResponse String])
  -> (String -> IO (LlmResponse String))
  -> (String -> IO ())
  -> Int
  -> String
  -> IO (Either LlmError String)
distributionAnalysisPipelineWith callFn analysisFn logger n cityName = do
  logger $ "=== 분포 분석 파이프라인 (" <> show n <> "회 호출) ==="

  logger "=== 1단계: N개 에이전트 병렬 호출 (비결정적) ==="
  let prompt = "'" <> cityName <> "'의 인구를 만 단위 정수로만 답하세요."
  responses <- callFn n prompt

  logger "=== 2단계: LLM 분포 분석 호출 (비결정적) ==="
  let numbered =
        zipWith
          (\i r -> "  " <> show (i :: Int) <> ". " <> rawContent r)
          [1 ..]
          responses
      metaPrompt =
        "다음은 '"
          <> cityName
          <> "'의 인구에 대한 "
          <> show n
          <> "개의 LLM 응답입니다:\n"
          <> unlines numbered
          <> "\n이 응답들의 분포를 분석하여, 가장 신뢰할 수 있는 값을 "
          <> "만 단위 정수 하나로만 답하세요. 다른 설명 없이 숫자만 출력하세요."
  logger $ "분포 분석 입력 응답 수: " <> show (length responses)
  analysisResponse <- analysisFn metaPrompt
  logger $ "분포 분석 결과: " <> rawContent analysisResponse

  logger "=== 3단계: 검증 관문 (비결정적 → 결정적) ==="
  let verified = verifyWith parseIntFromText (> 0) analysisResponse
  case verified of
    Left err -> do
      logger $ renderLlmError err
      pure $ Left err
    Right v -> do
      logger "=== 4단계: 결정적 처리 ==="
      let result = classifyPopulation v
      logger $ "결과: " <> result
      pure $ Right result
