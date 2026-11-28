module Lib
    ( appRunner
    ) where

import           Flow                           ((<|))

import           Statistics.Distribution
import           Statistics.Distribution.Normal


d1 :: (Floating a)
   => a
   -> a
   -> a
   -> a
   -> a
   -> a
d1 s k r t sigma = (log (s / k) + (r + sigma^2 / 2) * t) / (sigma * sqrt t)

d2 :: (Floating a)
   => a
   -> a
   -> a
   -> a
   -> a
   -> a
d2 s k r t sigma = d1 s k r t sigma - sigma * sqrt t


cumulativeNormal :: Double -> Double
cumulativeNormal = cumulative (standard :: NormalDistribution)


blackScholesCall :: Double
                 -> Double
                 -> Double
                 -> Double
                 -> Double
                 -> Double
blackScholesCall s k r t sigma =
  s * cumulativeNormal (d1 s k r t sigma) - k * exp (-r * t) * cumulativeNormal (d2 s k r t sigma)


blackScholesPut :: Double
                -> Double
                -> Double
                -> Double
                -> Double
                -> Double
blackScholesPut s k r t sigma =
  k * exp (-r * t) * cumulativeNormal (-d2 s k r t sigma) - s * cumulativeNormal (-d1 s k r t sigma)


appRunner :: IO ()
appRunner = do
  let s     = 100.0
  let k     = 100.0
  let r     =   0.05
  let t     =   1.0
  let sigma =   0.2

  putStrLn <| "Call Option Price: " <> show (blackScholesCall s k r t sigma)
  putStrLn <| "Put Option Price: " <> show (blackScholesPut s k r t sigma)
