module Lib
    where

someFunc :: IO ()
someFunc = putStrLn "someFunc"





solution :: Int -> Int -> Int
solution = calc 0
  where
    calc :: Int -> Int -> Int -> Int
    calc _   _ 0 = error "Error: divided by 0"
    calc acc 1 _ = acc
    calc acc x y | x `mod` y == 0 = calc (acc + 1) (x `div` y) y
                 | otherwise      = calc (acc + 1) (x - 1) y
