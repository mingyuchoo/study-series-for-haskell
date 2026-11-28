module Lib
    where

import           Control.Parallel
import           Control.Parallel.Strategies

import           Data.Int


isPrime :: Int32 -> Bool
isPrime x = all (\n -> x `mod` n /= 0) [2..toEnum (floor $ sqrt $ fromIntegral x)]


arr :: [Int32]
arr = [2..1000000]


reduceP :: (b -> a) -> (a -> a -> a) -> [b] -> a
reduceP f _ [x] = f x
reduceP f (<+>) xs =
    (ys `par` zs) `pseq` (ys <+> zs)
  where
    len = length xs
    (ys',zs') = splitAt (len `div` 2) xs
    ys = reduceP f (<+>) ys'
    zs = reduceP f (<+>) zs'


someFunc :: IO ()
someFunc = do
    let primes = reduceP (fromEnum . isPrime) (+) arr
    putStr "primes: " >> print primes
