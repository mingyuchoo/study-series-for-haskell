{-# LANGUAGE BangPatterns #-}

module HaskellGPT.LLM
  ( LLM (..)
  , computeGradients
  , crossEntropyLoss
  , detokenize
  , forwardLLM
  , greedyDecode
  , networkDescription
  , newLLM
  , predict
  , softmax
  , tokenize
  , totalParameters
  , train
  , trainStep
  ) where

import Control.Monad (foldM)

import Data.Char (isAlphaNum, isPunctuation)
import Data.List (foldl', intercalate)
import Data.Maybe (fromMaybe, isJust)

import HaskellGPT.Types (Layer (..), Matrix, SomeLayer (..), clipGradients, maxSeqLen)
import HaskellGPT.Vocab (Vocab, decode, encode, vocabSize)

import Numeric.LinearAlgebra (konst, rows, (><))
import Numeric.LinearAlgebra qualified as LA

data LLM = LLM
  { llmVocab   :: !Vocab
  , llmNetwork :: ![SomeLayer]
  }

newLLM :: Vocab -> [SomeLayer] -> LLM
newLLM vocab network =
  LLM
    { llmVocab = vocab
    , llmNetwork = network
    }

networkDescription :: LLM -> String
networkDescription llm =
  let layerTypes = map layerType (llmNetwork llm)
      numbered = zipWith (\i t -> show (i :: Int) ++ ". " ++ t) [1 ..] layerTypes
   in "Network Architecture:\n" ++ intercalate "\n" numbered

totalParameters :: LLM -> Int
totalParameters llm = sum $ map parameters (llmNetwork llm)

tokenize :: LLM -> String -> [Int]
tokenize llm text =
  let vocab = llmVocab llm
      tokens = tokenizeText vocab text
      unkId = fromMaybe 1 $ encode vocab "[UNK]"
      tokenIds = map (\token -> fromMaybe unkId $ encode vocab token) tokens
   in tokenIds

tokenizeText :: Vocab -> String -> [String]
tokenizeText vocab text = concatMap (splitWord vocab) (words text)

splitWord :: Vocab -> String -> [String]
splitWord _ [] = []
splitWord vocab str
  | isJust (encode vocab str) = [str]
  | otherwise =
      let (alphanum, rest) = span isAlphaNum str
          (punct, remaining) = span isPunctuation rest
       in case (alphanum, punct) of
            ("", "") -> [take 1 str] ++ splitWord vocab (drop 1 str)
            _ ->
              filter (not . null) [alphanum, punct]
                ++ splitWord vocab remaining

detokenize :: LLM -> [Int] -> String
detokenize llm tokenIds =
  let vocab = llmVocab llm
      tokens = map (\tid -> fromMaybe "[UNK]" $ decode vocab tid) tokenIds
      filtered = takeWhile (/= "</s>") tokens
   in
      unwords filtered

forwardLLM :: LLM -> [Int] -> (LLM, Matrix Float)
forwardLLM llm tokenIds =
  if null tokenIds
    then
      let vocabSz = vocabSize (llmVocab llm)
          emptyOutput = konst 0 (1, vocabSz)
       in (llm, emptyOutput)
    else
      let
        truncatedIds = take maxSeqLen tokenIds
        seqLen = length truncatedIds

        input = (1 >< seqLen) (map fromIntegral truncatedIds)

        (updatedLayers, output) = foldl' passLayer ([], input) (llmNetwork llm)

        llm' = llm {llmNetwork = reverse updatedLayers}
       in
        (llm', output)
  where
    passLayer (accLayers, currentInput) layer =
      let (layer', output) = forward layer currentInput
       in (layer' : accLayers, output)

softmax :: Matrix Float -> Matrix Float
softmax m = LA.fromRows $ map softmaxRow (LA.toRows m)
  where
    softmaxRow row =
      let rowList = LA.toList row
          maxVal = maximum rowList
          exps = map (\x -> exp (x - maxVal)) rowList
          sumExp = sum exps
          probs = map (/ sumExp) exps
       in LA.fromList probs

greedyDecode :: Matrix Float -> [Int]
greedyDecode probs =
  let rows' = LA.toRows probs
      maxIndices = map (maxIndex . LA.toList) rows'
   in maxIndices
  where
    maxIndex xs = snd $ maximum $ zip xs [0 ..]

predict :: LLM -> String -> String
predict llm inputText
  | null inputText = ""
  | otherwise =
      let
        tokenIds = tokenize llm inputText
       in
        if null tokenIds
          then ""
          else
            let
              (llm', logits) = forwardLLM llm tokenIds

              probs = softmax logits

              predictedIds = greedyDecode probs

              outputText = detokenize llm' predictedIds
             in
              outputText

crossEntropyLoss :: Matrix Float -> [Int] -> Float
crossEntropyLoss probs targets =
  let epsilon = 1e-15
      probRows = LA.toRows probs
      losses =
        zipWith
          ( \row target ->
              let probList = LA.toList row
                  prob =
                    if target >= 0 && target < length probList
                      then probList !! target
                      else epsilon
                  stableProb = max prob epsilon
               in -log stableProb
          )
          probRows
          targets
      totalLoss = sum losses
      avgLoss = totalLoss / fromIntegral (length targets)
   in avgLoss

computeGradients :: Matrix Float -> [Int] -> Matrix Float
computeGradients probs targets =
  let probRows = LA.toRows probs
      gradRows =
        zipWith
          ( \row target ->
              let rowList = LA.toList row
                  gradList =
                    zipWith
                      ( \i p ->
                          if i == target then p - 1.0 else p
                      )
                      [0 ..]
                      rowList
               in LA.fromList gradList
          )
          probRows
          targets
   in LA.fromRows gradRows

trainStep :: LLM -> String -> Float -> (LLM, Float)
trainStep llm text lr =
  let tokenIds = tokenize llm text
   in if null tokenIds
        then (llm, 0.0)
        else
          let
            (llm', logits) = forwardLLM llm tokenIds

            probs = softmax logits

            targets =
              if length tokenIds > 1
                then tail tokenIds
                else tokenIds

            seqLen = min (rows probs) (length targets)
            probs' = LA.takeRows seqLen probs
            targets' = take seqLen targets

            loss = crossEntropyLoss probs' targets'

            grads = computeGradients probs' targets'

            clippedGrads = clipGradients grads 5.0

            (updatedLayers, _) = foldr backwardLayer ([], clippedGrads) (llmNetwork llm')

            llm'' = llm' {llmNetwork = updatedLayers}
           in
            (llm'', loss)
  where
    backwardLayer layer (accLayers, currentGrads) =
      let (layer', inputGrads) = backward layer currentGrads lr
       in (layer' : accLayers, inputGrads)

train :: LLM -> [String] -> Int -> Float -> IO LLM
train llm texts epochs lr = do
  foldM trainEpoch llm [1 .. epochs]
  where
    trainEpoch model epoch = do
      putStrLn $ "Epoch " ++ show epoch ++ "/" ++ show epochs

      (model', losses) <- foldM trainText (model, []) texts

      let avgLoss = if null losses then 0.0 else sum losses / fromIntegral (length losses)
      putStrLn $ "  Average Loss: " ++ show avgLoss

      return model'

    trainText (model, losses) text = do
      let (model', loss) = trainStep model text lr
      return (model', loss : losses)
