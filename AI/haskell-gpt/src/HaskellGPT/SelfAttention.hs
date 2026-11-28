{-# LANGUAGE BangPatterns #-}

module HaskellGPT.SelfAttention
  ( SelfAttention (..)
  , attention
  , computeQKV
  , newSelfAttention
  , softmax
  , softmaxBackward
  ) where

import HaskellGPT.Adam (Adam, initAdam, stepAdam)
import HaskellGPT.Types (Layer (..), Matrix, xavierInit)

import Numeric.LinearAlgebra (cols, scale, tr)
import Numeric.LinearAlgebra qualified as LA

data SelfAttention = SelfAttention
  { saEmbeddingDim     :: !Int
  , saWq               :: !(Matrix Float)
  , saWk               :: !(Matrix Float)
  , saWv               :: !(Matrix Float)
  , saCachedInput      :: !(Maybe (Matrix Float))
  , saCachedQ          :: !(Maybe (Matrix Float))
  , saCachedK          :: !(Maybe (Matrix Float))
  , saCachedV          :: !(Maybe (Matrix Float))
  , saCachedAttnScores :: !(Maybe (Matrix Float))
  , saOptimizerWq      :: !Adam
  , saOptimizerWk      :: !Adam
  , saOptimizerWv      :: !Adam
  }
  deriving (Show)

newSelfAttention :: Int -> IO SelfAttention
newSelfAttention embDim = do
  wq <- xavierInit embDim embDim
  wk <- xavierInit embDim embDim
  wv <- xavierInit embDim embDim

  let optWq = initAdam (embDim, embDim)
  let optWk = initAdam (embDim, embDim)
  let optWv = initAdam (embDim, embDim)

  return
    SelfAttention
      { saEmbeddingDim = embDim
      , saWq = wq
      , saWk = wk
      , saWv = wv
      , saCachedInput = Nothing
      , saCachedQ = Nothing
      , saCachedK = Nothing
      , saCachedV = Nothing
      , saCachedAttnScores = Nothing
      , saOptimizerWq = optWq
      , saOptimizerWk = optWk
      , saOptimizerWv = optWv
      }

computeQKV :: SelfAttention -> Matrix Float -> (Matrix Float, Matrix Float, Matrix Float)
computeQKV sa input =
  let q = input LA.<> saWq sa
      k = input LA.<> saWk sa
      v = input LA.<> saWv sa
   in (q, k, v)

softmax :: Matrix Float -> Matrix Float
softmax m = LA.fromRows $ map softmaxRow (LA.toRows m)
  where
    softmaxRow row =
      let rowList = LA.toList row
          maxVal = maximum rowList
          exps = map (\x -> exp (x - maxVal)) rowList
          sumExp = sum exps
          normalized = map (/ sumExp) exps
       in LA.fromList normalized

softmaxBackward :: Matrix Float -> Matrix Float -> Matrix Float
softmaxBackward softmaxOutput upstreamGrad =
  LA.fromRows $ zipWith computeRowGrad (LA.toRows softmaxOutput) (LA.toRows upstreamGrad)
  where
    computeRowGrad sRow gRow =
      let s = LA.toList sRow
          g = LA.toList gRow
          sumSG = sum $ zipWith (*) s g
          grad = zipWith (\si gi -> si * (gi - sumSG)) s g
       in LA.fromList grad

attention :: Matrix Float -> Matrix Float -> Matrix Float -> Matrix Float
attention q k v =
  let
    scores = q LA.<> tr k

    dk = fromIntegral $ cols k
    scaledScores = scale (1.0 / sqrt dk) scores

    attnWeights = softmax scaledScores

    output = attnWeights LA.<> v
   in
    output

instance Layer SelfAttention where
  forward sa input =
    let
      (q, k, v) = computeQKV sa input

      scores = q LA.<> tr k
      dk = fromIntegral $ cols k
      scaledScores = scale (1.0 / sqrt dk) scores

      attnWeights = softmax scaledScores

      output = attnWeights LA.<> v

      sa' =
        sa
          { saCachedInput = Just input
          , saCachedQ = Just q
          , saCachedK = Just k
          , saCachedV = Just v
          , saCachedAttnScores = Just attnWeights
          }
     in
      (sa', output)

  backward sa grads lr =
    case (saCachedInput sa, saCachedQ sa, saCachedK sa, saCachedV sa, saCachedAttnScores sa) of
      (Just input, Just q, Just k, Just v, Just attnWeights) ->
        let dk = fromIntegral $ cols k
            scaleFactor = 1.0 / sqrt dk

            dAttnWeights = grads LA.<> tr v
            dV = tr attnWeights LA.<> grads

            dScaledScores = softmaxBackward attnWeights dAttnWeights

            dScores = scale scaleFactor dScaledScores

            dQ = dScores LA.<> k
            dK = tr dScores LA.<> q

            dWq = tr input LA.<> dQ
            dWk = tr input LA.<> dK
            dWv = tr input LA.<> dV

            (newOptWq, newWq) = stepAdam (saOptimizerWq sa) (saWq sa) dWq lr
            (newOptWk, newWk) = stepAdam (saOptimizerWk sa) (saWk sa) dWk lr
            (newOptWv, newWv) = stepAdam (saOptimizerWv sa) (saWv sa) dWv lr

            dInputFromQ = dQ LA.<> tr (saWq sa)
            dInputFromK = dK LA.<> tr (saWk sa)
            dInputFromV = dV LA.<> tr (saWv sa)
            inputGrads = dInputFromQ + dInputFromK + dInputFromV

            sa' =
              sa
                { saWq = newWq
                , saWk = newWk
                , saWv = newWv
                , saOptimizerWq = newOptWq
                , saOptimizerWk = newOptWk
                , saOptimizerWv = newOptWv
                , saCachedInput = Nothing
                , saCachedQ = Nothing
                , saCachedK = Nothing
                , saCachedV = Nothing
                , saCachedAttnScores = Nothing
                }
         in (sa', inputGrads)
      _ -> error "SelfAttention: backward called before forward"

  layerType _ = "SelfAttention"

  parameters sa =
    let embDim = saEmbeddingDim sa
     in
        3 * embDim * embDim
