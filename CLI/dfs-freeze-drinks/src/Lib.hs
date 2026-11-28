module Lib
    where

import           Control.Lens (element, (&), (.~))

import           Data.Kind    (Type)
import           Data.Maybe   (mapMaybe)

import           Flow         ((<|))

someFunc :: IO ()
someFunc = do
  print <| snd <| driver matrix1
  print <| snd <| driver matrix2




type Coordinate :: Type
type Coordinate = (Int, Int)

type Matrix :: Type
type Matrix = [[Int]]

matrix1 :: Matrix
matrix1 = [ [0,0,1]
          , [0,1,0]
          , [1,0,1]
          ]

matrix2 :: Matrix
matrix2 = [ [0,0,1,1,0]
          , [0,0,0,1,1]
          , [1,1,1,1,1]
          , [0,0,0,0,0]
          ]


getPos :: (Int, Int) -> Matrix -> Coordinate -> [Coordinate]
getPos (row,col) m (i,j) = mapMaybe func dirs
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
          0 -> Just (i+x,j+y)
          _ -> Nothing



type Accumulate :: Type
type Accumulate = (Matrix, Int)

driver :: Matrix -> Accumulate
driver m = foldl func (m, 0) [(i,j) | i <- [0..row-1], j <- [0..col-1]]
  where
    row = length m
    col = length <| head m
    func :: Accumulate -> (Int, Int) -> Accumulate
    func (n,c) p =
      if result
        then (newM,c+1)
        else (newM,c)
      where
        (newM,result) = starter n p


starter :: Matrix -> (Int, Int) -> (Matrix, Bool)
starter m p = visit' (m, False) [p]

visit' :: (Matrix, Bool) ->  [Coordinate] -> (Matrix, Bool)
visit' v []            = v
visit' v@(m, _) (c:cs) = visit' (visit' (visitMatrix v c) (getPos (row,col) m c)) cs
  where
    row = length m
    col = length <| head m


visitMatrix :: (Matrix, Bool) -> Coordinate -> (Matrix, Bool)
visitMatrix (m,b) (x,y) =
  case m !! x !! y of
    0 -> (m & element x . element y .~ 2, True)
    _ -> (m,b)
