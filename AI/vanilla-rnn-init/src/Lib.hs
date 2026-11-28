{-# LANGUAGE LambdaCase #-}

module Lib
  ( trainExample
  ) where

import System.Random

type Vector = [Double]

type Matrix = [[Double]]

data RNNParams = RNNParams
  { wxh :: Matrix
  , whh :: Matrix
  , why :: Matrix
  , bh  :: Vector
  , by  :: Vector
  }
  deriving (Show)

newtype RNNState = RNNState { hiddenState :: Vector }
  deriving (Show)


matVecMul :: Matrix -> Vector -> Vector
matVecMul m v = map (sum . zipWith (*) v) m

vecAdd :: Vector -> Vector -> Vector
vecAdd = zipWith (+)

vecSub :: Vector -> Vector -> Vector
vecSub = zipWith (-)

vecScale :: Double -> Vector -> Vector
vecScale s = map (* s)

outerProduct :: Vector -> Vector -> Matrix
outerProduct v1 v2 = [[x * y | y <- v2] | x <- v1]

transpose :: Matrix -> Matrix
transpose [] = []
transpose ([] : _) = []
transpose m =
  map (\case (x : _) -> x; [] -> error "transpose: empty row") m
    : transpose (map (\case (_ : xs) -> xs; [] -> []) m)

matAdd :: Matrix -> Matrix -> Matrix
matAdd = zipWith (zipWith (+))


tanhActivation :: Vector -> Vector
tanhActivation = map tanh

tanhDerivative :: Vector -> Vector
tanhDerivative = map (\x -> 1 - x * x)

softmax :: Vector -> Vector
softmax xs = map (/ sumExp) expXs
  where
    maxX = maximum xs
    expXs = map (\x -> exp (x - maxX)) xs
    sumExp = sum expXs


randomMatrix :: Int -> Int -> StdGen -> (Matrix, StdGen)
randomMatrix rows cols gen =
  let (values, gen') = randomList (rows * cols) gen
      scale = 0.01
   in (chunksOf cols (map (* scale) values), gen')

randomVector :: Int -> StdGen -> (Vector, StdGen)
randomVector n gen =
  let (values, gen') = randomList n gen
   in (values, gen')

randomList :: Int -> StdGen -> ([Double], StdGen)
randomList 0 gen = ([], gen)
randomList n gen =
  let (x, gen') = randomR (-1.0, 1.0) gen
      (xs, gen'') = randomList (n - 1) gen'
   in (x : xs, gen'')

chunksOf :: Int -> [a] -> [[a]]
chunksOf _ [] = []
chunksOf n xs = take n xs : chunksOf n (drop n xs)

initRNN :: Int -> Int -> Int -> StdGen -> RNNParams
initRNN inputSize hiddenSize outputSize gen =
  let (wxh', gen1) = randomMatrix hiddenSize inputSize gen
      (whh', gen2) = randomMatrix hiddenSize hiddenSize gen1
      (why', gen3) = randomMatrix outputSize hiddenSize gen2
      (bh', gen4) = randomVector hiddenSize gen3
      (by', _) = randomVector outputSize gen4
   in RNNParams wxh' whh' why' bh' by'

initHiddenState :: Int -> RNNState
initHiddenState hiddenSize = RNNState (replicate hiddenSize 0.0)


rnnStep :: RNNParams -> RNNState -> Vector -> (Vector, RNNState, Vector)
rnnStep params state input =
  let h_prev = hiddenState state
      h_raw =
        (wxh params `matVecMul` input)
          `vecAdd` (whh params `matVecMul` h_prev)
          `vecAdd` bh params
      h_t = tanhActivation h_raw
      y_raw = (why params `matVecMul` h_t) `vecAdd` by params
      y_t = softmax y_raw
      newState = RNNState h_t
   in (y_t, newState, h_t)

rnnForward :: RNNParams -> RNNState -> [Vector] -> ([Vector], [RNNState])
rnnForward params initState inputs = go initState inputs [] []
  where
    go _ [] outputs states = (reverse outputs, reverse states)
    go state (x : xs) outputs states =
      let (y, newState, _) = rnnStep params state x
       in go newState xs (y : outputs) (newState : states)


data RNNGradients = RNNGradients
  { dwxh :: Matrix
  , dwhh :: Matrix
  , dwhy :: Matrix
  , dbh  :: Vector
  , dby  :: Vector
  }
  deriving (Show)

zeroGradients :: Int -> Int -> Int -> RNNGradients
zeroGradients inputSize hiddenSize outputSize =
  RNNGradients
    { dwxh = replicate hiddenSize (replicate inputSize 0.0),
      dwhh = replicate hiddenSize (replicate hiddenSize 0.0),
      dwhy = replicate outputSize (replicate hiddenSize 0.0),
      dbh = replicate hiddenSize 0.0,
      dby = replicate outputSize 0.0
    }

addGradients :: RNNGradients -> RNNGradients -> RNNGradients
addGradients g1 g2 =
  RNNGradients
    { dwxh = matAdd (dwxh g1) (dwxh g2),
      dwhh = matAdd (dwhh g1) (dwhh g2),
      dwhy = matAdd (dwhy g1) (dwhy g2),
      dbh = vecAdd (dbh g1) (dbh g2),
      dby = vecAdd (dby g1) (dby g2)
    }

updateParams :: Double -> RNNParams -> RNNGradients -> RNNParams
updateParams lr params grads =
  RNNParams
    { wxh = matAdd (wxh params) (scaleMatrix (-lr) (dwxh grads)),
      whh = matAdd (whh params) (scaleMatrix (-lr) (dwhh grads)),
      why = matAdd (why params) (scaleMatrix (-lr) (dwhy grads)),
      bh = vecAdd (bh params) (vecScale (-lr) (dbh grads)),
      by = vecAdd (by params) (vecScale (-lr) (dby grads))
    }
  where
    scaleMatrix s = map (map (* s))

crossEntropyLoss :: Vector -> Vector -> Double
crossEntropyLoss target output =
  negate $ sum $ zipWith (\t o -> t * log (o + 1e-8)) target output


trainExample :: IO ()
trainExample = do
  gen <- getStdGen
  let inputSize = 3
      hiddenSize = 5
      outputSize = 3
      learningRate = 0.1
      epochs = 500

  let params = initRNN inputSize hiddenSize outputSize gen

  let inputs = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
      targets = [[0, 1, 0], [0, 0, 1], [1, 0, 0]]

  putStrLn "RNN 학습 시작..."
  let trainedParams = trainLoop params inputs targets learningRate epochs

  putStrLn "\n학습된 모델 테스트:"
  let (outputs, _) = rnnForward trainedParams (initHiddenState hiddenSize) inputs
  mapM_
    ( \(i, o, t) -> do
        putStrLn $ "입력: " ++ show i
        putStrLn $ "예측: " ++ show o
        putStrLn $ "정답: " ++ show t
        putStrLn ""
    )
    (zip3 inputs outputs targets)

trainLoop :: RNNParams -> [Vector] -> [Vector] -> Double -> Int -> RNNParams
trainLoop params _ _ _ 0 = params
trainLoop params inputs targets lr epochs =
  let (outputs, states) = rnnForward params (initHiddenState (length (bh params))) inputs
      loss = sum $ zipWith crossEntropyLoss targets outputs
      grads = computeSimpleGradients params inputs targets outputs states
      newParams = updateParams lr params grads
   in if epochs `mod` 10 == 0
        then
          trace
            ("Epoch " ++ show (100 - epochs + 1) ++ ", Loss: " ++ show loss)
            (trainLoop newParams inputs targets lr (epochs - 1))
        else trainLoop newParams inputs targets lr (epochs - 1)

computeSimpleGradients :: RNNParams -> [Vector] -> [Vector] -> [Vector] -> [RNNState] -> RNNGradients
computeSimpleGradients params inputs targets outputs states =
  let inputSize = case inputs of (x : _) -> length x; [] -> 0
      hiddenSize = length (bh params)
      outputSize = length (by params)
      zeroGrads = zeroGradients inputSize hiddenSize outputSize
      gradsWithHidden = reverse $ go (reverse inputs) (reverse targets) (reverse outputs) (reverse states) (replicate hiddenSize 0.0) []
   in foldr addGradients zeroGrads gradsWithHidden
  where
    go [] [] [] [] _ acc = acc
    go (inp : inps) (tgt : tgts) (out : outs) (st : sts) dh_next acc =
      let grad = computeStepGradients params inp tgt out (hiddenState st) dh_next
          dh_next' = matVecMul (transpose (whh params)) (dbh grad)
       in go inps tgts outs sts dh_next' (grad : acc)
    go _ _ _ _ _ acc = acc

computeStepGradients :: RNNParams -> Vector -> Vector -> Vector -> Vector -> Vector -> RNNGradients
computeStepGradients params input target output h_t dh_next =
  let
      dy = vecSub output target
      dh_raw = vecAdd (matVecMul (transpose (why params)) dy) dh_next
      dh = zipWith (*) dh_raw (tanhDerivative h_t)
   in RNNGradients
        { dwxh = outerProduct dh input,
          dwhh = outerProduct dh h_t,
          dwhy = outerProduct dy h_t,
          dbh = dh,
          dby = dy
        }

trace :: String -> a -> a
trace msg = seq (length msg)
