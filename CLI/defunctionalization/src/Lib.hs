module Lib
    ( someFunc
    ) where

import           Data.Kind (Type)


increment :: [Int] -> [Int]
increment = map (+ 1)

incrementBy :: Int -> [Int] -> [Int]
incrementBy x = map (+ x)

double :: [Int] -> [Int]
double = map (* 2)

square :: [Int] -> [Int]
square = map (^ 2)



type ListOperation :: Type
data ListOperation = Increment
                   | IncrementBy Int
                   | Double
                   | Square

applyOperation :: ListOperation -> [Int] -> [Int]
applyOperation Increment       = increment
applyOperation (IncrementBy x) = incrementBy x
applyOperation Double          = double
applyOperation Square          = square

someFunc :: IO ()

someFunc = do
  let nums :: [Int]
      nums = [1, 2, 3, 4]

  print $ increment nums
  print $ incrementBy 3 nums
  print $ double nums
  print $ square nums
  print "-------------------"

  print $ applyOperation Increment nums
  print $ applyOperation (IncrementBy 3) nums
  print $ applyOperation Double nums
  print $ applyOperation Square nums
