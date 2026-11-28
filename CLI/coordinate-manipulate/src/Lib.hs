module Lib
    where

import           Text.Printf (printf)




someFunc :: IO ()
someFunc = do
  let config = Config { rotAt = (0.5, 0.5)
                      , theta = pi / 4
                      , ofs   = (-0.5, -0.5)
                      }
  let unitRect = [ (0, 0)
                 , (0, 1)
                 , (1, 1)
                 , (1, 0)
                 ]
  let convertedRect = map (convertByConfig config) unitRect

  mapM_ (uncurry (printf "(%.6f,%.6f)\n")) convertedRect


type Coordinate = (Double, Double)

type Radian = Double

data Config = Config { rotAt :: Coordinate
                     , theta :: Radian
                     , ofs   :: Coordinate
                     }


trans :: Coordinate
      -> Coordinate
      -> Coordinate
trans (dx, dy) (x, y) = (x + dx, y + dy)


rotate :: Radian
       -> Coordinate
       -> Coordinate
rotate t (x,y) = (cos t * x - sin t * y, sin t * x + cos t * y)


transByConfig :: Config
              -> Coordinate
              -> Coordinate
transByConfig config = trans (ofs config)


rotateByConfig :: Config
               -> Coordinate
               -> Coordinate
rotateByConfig config = postTrans . rotate (theta config) . preTrans
  where
    rotateAt  = rotAt config
    preTrans  = trans (rotate pi rotateAt)
    postTrans = trans rotateAt


convertByConfig :: Config
                -> Coordinate
                -> Coordinate
convertByConfig config = transByConfig config . rotateByConfig config

