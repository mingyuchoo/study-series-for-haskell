{-# LANGUAGE OverloadedStrings #-}

module LlmSafe.Verify
  ( parseIntFromText
  , verify
  , verifyByConsensus
  , verifyConfidence
  , verifyWith
  ) where

import Data.List (group, maximumBy, sort)
import Data.Ord (comparing)

import LlmSafe.Types
  ( Confidence (..)
  , LlmError (..)
  , LlmResponse (..)
  , Verified
  , mkVerified
  )

verify
  :: (a -> Bool)
  -> String
  -> LlmResponse a
  -> Either LlmError (Verified a)
verify predicate errorMsg response
  | predicate (rawContent response) = Right $ mkVerified (rawContent response)
  | otherwise = Left $ VerificationFailed errorMsg

verifyConfidence
  :: Confidence
  -> LlmResponse a
  -> Either LlmError (Verified a)
verifyConfidence minConf response
  | confidence response >= minConf = Right $ mkVerified (rawContent response)
  | otherwise = Left $ LowConfidence (confidence response)

verifyWith
  :: (String -> Either String a)
  -> (a -> Bool)
  -> LlmResponse String
  -> Either LlmError (Verified a)
verifyWith parser predicate response =
  case parser (rawContent response) of
    Left err -> Left $ ParseError err
    Right parsed
      | predicate parsed -> Right $ mkVerified parsed
      | otherwise -> Left $ VerificationFailed "파싱 성공했으나 검증 실패"

verifyByConsensus
  :: (Ord a)
  => (String -> Either String a)
  -> [LlmResponse String]
  -> Either LlmError (Verified a)
verifyByConsensus _parser [] = Left $ ConsensusNotReached "응답 없음"
verifyByConsensus parser responses =
  let parsed = [p | r <- responses, Right p <- [parser (rawContent r)]]
      total = length responses
      grouped = group . sort $ parsed
   in case grouped of
        [] -> Left $ ConsensusNotReached "파싱 가능한 응답 없음"
        gs ->
          let (best, count) =
                maximumBy
                  (comparing snd)
                  [(headSafe g, length g) | g <- gs]
              threshold = total `div` 2 + 1
           in if count >= threshold
                then Right $ mkVerified best
                else
                  Left
                    $ ConsensusNotReached
                    $ "최빈 응답 "
                      <> show count
                      <> "/"
                      <> show total
                      <> " (과반수 "
                      <> show threshold
                      <> " 필요)"
  where
    headSafe (x : _) = x
    headSafe [] = error "LlmSafe.Verify: impossible — group never produces empty sublists"

parseIntFromText :: String -> Either String Int
parseIntFromText s =
  case reads (filter (`elem` ['0' .. '9']) s) of
    [(n, "")] -> Right n
    _         -> Left $ "정수를 파싱할 수 없음: " <> s
