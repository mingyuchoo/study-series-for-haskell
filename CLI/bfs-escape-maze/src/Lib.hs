module Lib
    where

import           Control.Lens (element, (&), (.~))

import           Data.Kind    (Type)
import           Data.Maybe   (mapMaybe)

import           Flow         ((<|))

someFunc :: IO ()
someFunc = putStrLn "someFunc"




type Coordinate :: Type
type Coordinate = (Int, Int)

type Accumulate :: Type
type Accumulate = (Matrix, Int)

type Matrix :: Type
type Matrix = [[Int]]

matrix1 :: Matrix
matrix1 = [ [1,1,0]
          , [0,1,0]
          , [0,1,1]
          ]

matrix2 :: Matrix
matrix2 = [ [1,0,1,0,1,0]
          , [1,1,1,1,1,1]
          , [0,0,0,0,0,1]
          , [1,1,1,1,1,1]
          , [1,1,1,1,1,1]
          ]



driver :: Matrix -> Accumulate
driver m = undefined



starter :: Matrix -> (Int, Int) -> (Matrix, Int)
starter m p = visit (m, 1) [p]

visit :: (Matrix, Int) -> [Coordinate] -> (Matrix, Int)
visit v []            = v
visit v@(m, n) (c:cs) = undefined



visitMatrix :: (Matrix, Int) -> Coordinate -> (Matrix, Int)
visitMatrix (m,n) (x,y) =
  case m !! x !! y of
    0 -> (m & element x . element y .~ 2, n+1)
    _ -> (m,n)



getPos :: (Int, Int) -> Matrix -> Coordinate -> [Coordinate]
getPos (row,col) m (i,j) =
    mapMaybe func dirs
  where
    dirs :: [Coordinate]
    dirs = [ ( 0,-1)
           , ( 0, 1)
           , (-1, 0)
           , ( 1, 0)
           ]
    func (x,y)
      | (i+x) < 0 || (i+x) >= row = Nothing
      | (j+y) < 0 || (j+y) >= col = Nothing
      | otherwise = case m !! (i+x) !! (j+y) of
          0 -> Just (i+x, j+y)
          _ -> Nothing

