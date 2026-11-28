module Lib
    where

move :: Int
     -> (Int, Int)
     -> String
     -> (Int, Int)
move n (x, y) c | c == "L" = bound (x, y - 1) n
                | c == "R" = bound (x, y + 1) n
                | c == "U" = bound (x - 1, y) n
                | c == "D" = bound (x + 1, y) n
                | otherwise = error "error: coordinate-travel is incorrect."

bound :: (Int, Int)
      -> Int
      -> (Int, Int)
bound (x, y) b | x < 1     = (1, y)
               | x > b     = (b, y)
               | y < 1     = (x, 1)
               | y > b     = (x, b)
               | otherwise = (x, y)
