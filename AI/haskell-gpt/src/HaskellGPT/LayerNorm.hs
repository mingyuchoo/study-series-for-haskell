{-# LANGUAGE BangPatterns #-}

module HaskellGPT.LayerNorm
  ( LayerNorm (..)
  , newLayerNorm
  , normalize
  ) where

import HaskellGPT.Adam (Adam, initAdam, stepAdam)
import HaskellGPT.Types (Layer (..), Matrix)

import Numeric.LinearAlgebra (cmap, cols, konst, rows, (><))
import Numeric.LinearAlgebra qualified as LA

data LayerNorm = LayerNorm
  { lnEpsilon        :: !Float
  , lnGamma          :: !(Matrix Float)
  , lnBeta           :: !(Matrix Float)
  , lnCachedInput    :: !(Maybe (Matrix Float))
  , lnCachedMean     :: !(Maybe (Matrix Float))
  , lnCachedStd      :: !(Maybe (Matrix Float))
  , lnOptimizerGamma :: !Adam
  , lnOptimizerBeta  :: !Adam
  }
  deriving (Show)

newLayerNorm :: Int -> LayerNorm
newLayerNorm embDim =
  LayerNorm
    { lnEpsilon = 1e-5
    , lnGamma = konst 1 (1, embDim)
    , lnBeta = konst 0 (1, embDim)
    , lnCachedInput = Nothing
    , lnCachedMean = Nothing
    , lnCachedStd = Nothing
    , lnOptimizerGamma = initAdam (1, embDim)
    , lnOptimizerBeta = initAdam (1, embDim)
    }

rowMean :: Matrix Float -> Matrix Float
rowMean m =
  let nRows = rows m
      nCols = cols m
      means = map (\row -> sum (LA.toList row) / fromIntegral nCols) (LA.toRows m)
   in (nRows >< 1) means

rowStd :: Matrix Float -> Matrix Float -> Float -> Matrix Float
rowStd m means eps =
  let nRows = rows m
      nCols = cols m
      rowsList = LA.toRows m
      meansList = LA.toList $ LA.flatten means
      stds =
        zipWith
          ( \row mean ->
              let variance = sum [(x - mean) ** 2 | x <- LA.toList row] / fromIntegral nCols
               in sqrt (variance + eps)
          )
          rowsList
          meansList
   in (nRows >< 1) stds

normalize :: LayerNorm -> Matrix Float -> Matrix Float
normalize ln input =
  let eps = lnEpsilon ln
      gamma = lnGamma ln
      beta = lnBeta ln

      means = rowMean input
      stds = rowStd input means eps

      nRows = rows input
      normalized =
        LA.fromRows $
          zipWith3
            ( \row mean std ->
                let meanVal = LA.atIndex mean 0
                    stdVal = LA.atIndex std 0
                 in cmap (\x -> (x - meanVal) / stdVal) row
            )
            (LA.toRows input)
            (LA.toRows means)
            (LA.toRows stds)

      gammaRepeated = LA.fromRows $ replicate nRows (LA.flatten gamma)
      betaRepeated = LA.fromRows $ replicate nRows (LA.flatten beta)

      output = gammaRepeated * normalized + betaRepeated
   in output

instance Layer LayerNorm where
  forward ln input =
    let eps = lnEpsilon ln

        means = rowMean input
        stds = rowStd input means eps

        output = normalize ln input

        ln' =
          ln
            { lnCachedInput = Just input
            , lnCachedMean = Just means
            , lnCachedStd = Just stds
            }
     in (ln', output)

  backward ln grads lr =
    case (lnCachedInput ln, lnCachedMean ln, lnCachedStd ln) of
      (Just input, Just means, Just stds) ->
        let gamma = lnGamma ln
            nRows = rows input
            nCols = cols input

            normalized =
              LA.fromRows $
                zipWith3
                  ( \row mean std ->
                      let meanVal = LA.atIndex mean 0
                          stdVal = LA.atIndex std 0
                       in cmap (\x -> (x - meanVal) / stdVal) row
                  )
                  (LA.toRows input)
                  (LA.toRows means)
                  (LA.toRows stds)

            dGamma = LA.asRow $ LA.fromList $ map (sum . LA.toList) $ LA.toColumns (grads * normalized)

            dBeta = LA.asRow $ LA.fromList $ map (sum . LA.toList) $ LA.toColumns grads

            gammaRepeated = LA.fromRows $ replicate nRows (LA.flatten gamma)
            dNormalized = grads * gammaRepeated

            inputGrads =
              LA.fromRows $
                map
                  ( \i ->
                      let dNormRow = (LA.toRows dNormalized) !! i
                          normRow = (LA.toRows normalized) !! i
                          stdVal = (LA.toRows stds) !! i
                          s = LA.atIndex stdVal 0
                          dNormList = LA.toList dNormRow
                          normList = LA.toList normRow

                          meanDNorm = sum dNormList / fromIntegral nCols

                          meanDNormNorm = sum (zipWith (*) dNormList normList) / fromIntegral nCols

                          dInput = zipWith (\dn n -> (1 / s) * (dn - meanDNorm - n * meanDNormNorm)) dNormList normList
                       in LA.fromList dInput
                  )
                  [0 .. nRows - 1]

            (newOptGamma, newGamma) = stepAdam (lnOptimizerGamma ln) gamma dGamma lr
            (newOptBeta, newBeta) = stepAdam (lnOptimizerBeta ln) (lnBeta ln) dBeta lr

            ln' =
              ln
                { lnGamma = newGamma
                , lnBeta = newBeta
                , lnOptimizerGamma = newOptGamma
                , lnOptimizerBeta = newOptBeta
                , lnCachedInput = Nothing
                , lnCachedMean = Nothing
                , lnCachedStd = Nothing
                }
         in (ln', inputGrads)
      _ -> error "LayerNorm: backward called before forward"

  layerType _ = "LayerNorm"

  parameters ln =
    let embDim = cols (lnGamma ln)
     in
        embDim + embDim
