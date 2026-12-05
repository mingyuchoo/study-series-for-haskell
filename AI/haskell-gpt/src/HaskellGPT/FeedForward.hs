{-# LANGUAGE BangPatterns #-}

module HaskellGPT.FeedForward
  ( FeedForward (..)
  , newFeedForward
  , relu
  , reluDerivative
  ) where

import HaskellGPT.Adam (Adam, initAdam, stepAdam)
import HaskellGPT.Types (Layer (..), Matrix, heInit)

import Numeric.LinearAlgebra (cmap, cols, konst, rows, tr)
import Numeric.LinearAlgebra qualified as LA

data FeedForward = FeedForward
  { ffW1               :: !(Matrix Float)
  , ffB1               :: !(Matrix Float)
  , ffW2               :: !(Matrix Float)
  , ffB2               :: !(Matrix Float)
  , ffCachedInput      :: !(Maybe (Matrix Float))
  , ffCachedHiddenPre  :: !(Maybe (Matrix Float))
  , ffCachedHiddenPost :: !(Maybe (Matrix Float))
  , ffOptimizerW1      :: !Adam
  , ffOptimizerB1      :: !Adam
  , ffOptimizerW2      :: !Adam
  , ffOptimizerB2      :: !Adam
  }
  deriving (Show)

newFeedForward :: Int -> Int -> IO FeedForward
newFeedForward embDim hidDim = do
  w1 <- heInit embDim hidDim
  w2 <- heInit hidDim embDim

  let b1 = konst 0 (1, hidDim)
  let b2 = konst 0 (1, embDim)

  let optW1 = initAdam (embDim, hidDim)
  let optB1 = initAdam (1, hidDim)
  let optW2 = initAdam (hidDim, embDim)
  let optB2 = initAdam (1, embDim)

  return
    FeedForward
      { ffW1 = w1
      , ffB1 = b1
      , ffW2 = w2
      , ffB2 = b2
      , ffCachedInput = Nothing
      , ffCachedHiddenPre = Nothing
      , ffCachedHiddenPost = Nothing
      , ffOptimizerW1 = optW1
      , ffOptimizerB1 = optB1
      , ffOptimizerW2 = optW2
      , ffOptimizerB2 = optB2
      }

relu :: Matrix Float -> Matrix Float
relu = cmap (\x -> max 0 x)

reluDerivative :: Matrix Float -> Matrix Float
reluDerivative = cmap deriv
  where
    deriv x
      | x > 0 = 1
      | otherwise = 0

addBias :: Matrix Float -> Matrix Float -> Matrix Float
addBias input bias =
  let nRows = rows input
      biasRepeated = LA.fromRows $ replicate nRows (LA.flatten bias)
   in input + biasRepeated

instance Layer FeedForward where
  forward ff input =
    let
      hiddenPre = (input LA.<> ffW1 ff) `addBias` ffB1 ff

      hiddenPost = relu hiddenPre

      output = (hiddenPost LA.<> ffW2 ff) `addBias` ffB2 ff

      ff' =
        ff
          { ffCachedInput = Just input
          , ffCachedHiddenPre = Just hiddenPre
          , ffCachedHiddenPost = Just hiddenPost
          }
     in
      (ff', output)

  backward ff grads lr =
    case (ffCachedInput ff, ffCachedHiddenPre ff, ffCachedHiddenPost ff) of
      (Just input, Just hiddenPre, Just hiddenPost) ->
        let

          dB2 = LA.asRow $ LA.fromList $ map (sum . LA.toList) $ LA.toColumns grads

          dW2 = tr hiddenPost LA.<> grads

          dHiddenPost = grads LA.<> tr (ffW2 ff)

          reluGrad = reluDerivative hiddenPre
          dHiddenPre = dHiddenPost * reluGrad

          dB1 = LA.asRow $ LA.fromList $ map (sum . LA.toList) $ LA.toColumns dHiddenPre

          dW1 = tr input LA.<> dHiddenPre

          inputGrads = dHiddenPre LA.<> tr (ffW1 ff)

          (newOptW1, newW1) = stepAdam (ffOptimizerW1 ff) (ffW1 ff) dW1 lr
          (newOptB1, newB1) = stepAdam (ffOptimizerB1 ff) (ffB1 ff) dB1 lr
          (newOptW2, newW2) = stepAdam (ffOptimizerW2 ff) (ffW2 ff) dW2 lr
          (newOptB2, newB2) = stepAdam (ffOptimizerB2 ff) (ffB2 ff) dB2 lr

          ff' =
            ff
              { ffW1 = newW1
              , ffB1 = newB1
              , ffW2 = newW2
              , ffB2 = newB2
              , ffOptimizerW1 = newOptW1
              , ffOptimizerB1 = newOptB1
              , ffOptimizerW2 = newOptW2
              , ffOptimizerB2 = newOptB2
              , ffCachedInput = Nothing
              , ffCachedHiddenPre = Nothing
              , ffCachedHiddenPost = Nothing
              }
         in
          (ff', inputGrads)
      _ -> error "FeedForward: backward called before forward"

  layerType _ = "FeedForward"

  parameters ff =
    let embDim = cols (ffW2 ff)
        hidDim = cols (ffW1 ff)
     in
        (embDim * hidDim) + hidDim + (hidDim * embDim) + embDim
