{-# LANGUAGE ExistentialQuantification #-}

module HaskellGPT.Types
  ( Layer (..)
  , Matrix
  , SomeLayer (..)
  , clipGradients
  , embeddingDim
  , heInit
  , hiddenDim
  , l2Norm
  , maxSeqLen
  , randomMatrix
  , xavierInit
  ) where

import Numeric.LinearAlgebra (Matrix, cmap, sumElements, (><))
import Numeric.LinearAlgebra qualified as LA

import System.Random (newStdGen, randomRs)

maxSeqLen :: Int
maxSeqLen = 80

embeddingDim :: Int
embeddingDim = 128

hiddenDim :: Int
hiddenDim = 256

class Layer l where
  forward :: l -> Matrix Float -> (l, Matrix Float)

  backward :: l -> Matrix Float -> Float -> (l, Matrix Float)

  layerType :: l -> String

  parameters :: l -> Int

data SomeLayer = forall l. (Layer l) => SomeLayer l

instance Layer SomeLayer where
  forward (SomeLayer l) input =
    let (l', output) = forward l input
     in (SomeLayer l', output)

  backward (SomeLayer l) grads lr =
    let (l', inputGrads) = backward l grads lr
     in (SomeLayer l', inputGrads)

  layerType (SomeLayer l) = layerType l

  parameters (SomeLayer l) = parameters l


randomMatrix :: Int -> Int -> Float -> IO (Matrix Float)
randomMatrix nRows nCols scaleVal = do
  gen <- newStdGen
  let values = take (nRows * nCols) $ randomRs (-scaleVal, scaleVal) gen
  return $ (nRows >< nCols) values

xavierInit :: Int -> Int -> IO (Matrix Float)
xavierInit nRows nCols = do
  let scaleVal = sqrt (2.0 / fromIntegral (nRows + nCols))
  randomMatrix nRows nCols scaleVal

heInit :: Int -> Int -> IO (Matrix Float)
heInit nRows nCols = do
  let scaleVal = sqrt (2.0 / fromIntegral nRows)
  randomMatrix nRows nCols scaleVal

l2Norm :: Matrix Float -> Float
l2Norm m = sqrt $ sumElements $ cmap (** 2) m

clipGradients :: Matrix Float -> Float -> Matrix Float
clipGradients grads maxNorm =
  let norm = l2Norm grads
   in if norm > maxNorm
        then LA.scale (maxNorm / norm) grads
        else grads
