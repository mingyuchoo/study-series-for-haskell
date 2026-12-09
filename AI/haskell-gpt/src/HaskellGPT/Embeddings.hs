{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}

module HaskellGPT.Embeddings
  ( Embeddings (..)
  , embedTokens
  , initPositionalEmbeddings
  , initTokenEmbeddings
  , newEmbeddings
  ) where

import HaskellGPT.Adam (Adam, initAdam, stepAdam)
import HaskellGPT.Types (Layer (..), Matrix, embeddingDim, maxSeqLen, xavierInit)
import HaskellGPT.Vocab (Vocab, vocabSize)

import Numeric.LinearAlgebra (cols, konst, rows, (><))
import Numeric.LinearAlgebra qualified as LA

data Embeddings = Embeddings
  { embTokenEmbeddings      :: !(Matrix Float)
  , embPositionalEmbeddings :: !(Matrix Float)
  , embCachedInput          :: !(Maybe (Matrix Float))
  , embTokenOptimizer       :: !Adam
  , embPositionalOptimizer  :: !Adam
  }
  deriving (Show)

initTokenEmbeddings :: Int -> Int -> IO (Matrix Float)
initTokenEmbeddings vocabSz embDim = xavierInit vocabSz embDim

initPositionalEmbeddings :: Int -> Int -> Matrix Float
initPositionalEmbeddings maxSeq embDim =
  let positions = [0 .. maxSeq - 1]
      dims = [0 .. embDim - 1]
      values = [posEnc pos dim | pos <- positions, dim <- dims]
   in (maxSeq >< embDim) values
  where
    posEnc pos dim
      | even dim = sin angle
      | otherwise = cos angle
      where
        angle = fromIntegral pos / (10000 ** (fromIntegral (2 * (dim `div` 2)) / fromIntegral embDim))

newEmbeddings :: Vocab -> IO Embeddings
newEmbeddings vocab = do
  let vocabSz = vocabSize vocab
  let embDim = embeddingDim
  let maxSeq = maxSeqLen

  tokenEmb <- initTokenEmbeddings vocabSz embDim

  let posEmb = initPositionalEmbeddings maxSeq embDim

  let tokenOpt = initAdam (vocabSz, embDim)
  let posOpt = initAdam (maxSeq, embDim)

  return
    Embeddings
      { embTokenEmbeddings = tokenEmb
      , embPositionalEmbeddings = posEmb
      , embCachedInput = Nothing
      , embTokenOptimizer = tokenOpt
      , embPositionalOptimizer = posOpt
      }

embedTokens :: Embeddings -> [Int] -> Matrix Float
embedTokens emb tokenIds =
  let tokenEmb = embTokenEmbeddings emb
      embeddings = map (\tokenId -> LA.flatten $ tokenEmb LA.? [tokenId]) tokenIds
   in
      LA.fromRows embeddings

instance Layer Embeddings where
  forward emb input =
    let
      tokenIds = map round $ LA.toList $ LA.flatten input
      seqLen = length tokenIds

      tokenEmb = embedTokens emb tokenIds

      posEmb = LA.takeRows seqLen (embPositionalEmbeddings emb)

      output = tokenEmb + posEmb

      emb' = emb {embCachedInput = Just input}
     in
      (emb', output)

  backward emb grads lr =
    case embCachedInput emb of
      Nothing -> error "Embeddings: backward called before forward"
      Just input ->
        let
          tokenIds = map round $ LA.toList $ LA.flatten input
          seqLen = length tokenIds

          tokenEmb = embTokenEmbeddings emb
          vocabSz = rows tokenEmb
          embDim = cols tokenEmb

          tokenGrads = konst 0 (vocabSz, embDim)

          accumulateGrad tg (idx, gradRow)
            | idx >= 0 && idx < vocabSz =
                let rows' = LA.toRows tg
                    currentRow = rows' !! idx
                    updatedRow = currentRow + gradRow
                    newRows = take idx rows' ++ [updatedRow] ++ drop (idx + 1) rows'
                 in LA.fromRows newRows
            | otherwise = tg

          tokenGrads' =
            foldl
              accumulateGrad
              tokenGrads
              (zip tokenIds (LA.toRows grads))

          (newTokenOpt, newTokenEmb) = stepAdam (embTokenOptimizer emb) tokenEmb tokenGrads' lr


          emb' =
            emb
              { embTokenEmbeddings = newTokenEmb
              , embTokenOptimizer = newTokenOpt
              , embCachedInput = Nothing
              }

          inputGrads = konst 0 (1, seqLen)
         in
          (emb', inputGrads)

  layerType _ = "Embeddings"

  parameters emb =
    let tokenEmb = embTokenEmbeddings emb
        posEmb = embPositionalEmbeddings emb
     in (rows tokenEmb * cols tokenEmb) + (rows posEmb * cols posEmb)
