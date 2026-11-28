module Lib
    ( someFunc
    ) where

import           Data.Kind (Type)

someFunc :: IO ()
someFunc = do
  putStrLn $ solution ""
  putStrLn $ solution "a"
  putStrLn $ solution "aaaaabbbccccccddddddddd"

solution :: [Char] -> [Char]
solution [] = ""
solution (x:xs) = encode x xs 1
  where
    encode :: Char -> String -> Int -> String
    encode ch [] count = [ch] ++ show count
    encode ch (y:ys) count
      | ch == y = encode ch ys (count + 1)
      | otherwise = [ch] ++ show count ++ encode y ys 1
