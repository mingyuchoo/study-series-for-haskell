{-# LANGUAGE BangPatterns #-}

module HaskellGPT.Adam
  ( Adam (..)
  , initAdam
  , stepAdam
  ) where

import Numeric.LinearAlgebra (Matrix, add, cmap, konst, scale)

data Adam = Adam
  { adamBeta1    :: !Float
  , adamBeta2    :: !Float
  , adamEpsilon  :: !Float
  , adamTimestep :: !Int
  , adamM        :: !(Matrix Float)
  , adamV        :: !(Matrix Float)
  }
  deriving (Show)

initAdam :: (Int, Int) -> Adam
initAdam (nRows, nCols) =
  Adam
    { adamBeta1 = 0.9
    , adamBeta2 = 0.999
    , adamEpsilon = 1e-8
    , adamTimestep = 0
    , adamM = konst 0 (nRows, nCols)
    , adamV = konst 0 (nRows, nCols)
    }

stepAdam :: Adam -> Matrix Float -> Matrix Float -> Float -> (Adam, Matrix Float)
stepAdam adam params grads lr =
  let
    !t = adamTimestep adam + 1

    !beta1 = adamBeta1 adam
    !beta2 = adamBeta2 adam
    !eps = adamEpsilon adam

    !m = add (scale beta1 (adamM adam)) (scale (1 - beta1) grads)

    !gradSquared = cmap (** 2) grads
    !v = add (scale beta2 (adamV adam)) (scale (1 - beta2) gradSquared)

    !beta1T = beta1 ** fromIntegral t
    !beta2T = beta2 ** fromIntegral t
    !biasCorrection1 = 1 - beta1T
    !biasCorrection2 = 1 - beta2T

    !mHat = scale (1 / biasCorrection1) m

    !vHat = scale (1 / biasCorrection2) v

    !vHatSqrt = cmap sqrt vHat
    !vHatSqrtPlusEps = cmap (+ eps) vHatSqrt
    !denominator = vHatSqrtPlusEps
    !update = cmap (* lr) (mHat / denominator)
    !newParams = params - update

    !newAdam =
      adam
        { adamTimestep = t
        , adamM = m
        , adamV = v
        }
   in
    (newAdam, newParams)
