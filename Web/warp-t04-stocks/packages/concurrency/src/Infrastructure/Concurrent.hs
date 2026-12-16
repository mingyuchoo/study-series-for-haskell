module Infrastructure.Concurrent
  ( concurrently
  , concurrently3
  , concurrently4
  , mapConcurrently
  , mapConcurrentlyBounded
  , partitionBalanced
  , trySync
  ) where

import Control.Concurrent.Async (concurrently, mapConcurrently)
import Control.Concurrent.QSem (newQSem, signalQSem, waitQSem)
import Control.Exception
  ( SomeAsyncException
  , SomeException
  , bracket_
  , fromException
  , throwIO
  , try
  )

trySync :: IO a -> IO (Either SomeException a)
trySync action = do
  outcome <- try action
  case outcome of
    Left err | isAsync err -> throwIO err
    other -> pure other
  where
    isAsync err = case fromException err :: Maybe SomeAsyncException of
      Just _ -> True
      Nothing -> False

concurrently3 :: IO a -> IO b -> IO c -> IO (a, b, c)
concurrently3 first second third = do
  (a, (b, c)) <- concurrently first (concurrently second third)
  pure (a, b, c)

concurrently4 :: IO a -> IO b -> IO c -> IO d -> IO (a, b, c, d)
concurrently4 first second third fourth = do
  ((a, b), (c, d)) <- concurrently (concurrently first second) (concurrently third fourth)
  pure (a, b, c, d)

mapConcurrentlyBounded :: Int -> (a -> IO b) -> [a] -> IO [b]
mapConcurrentlyBounded limit action items
  | limit <= 1 = traverse action items
  | otherwise = do
      sem <- newQSem limit
      mapConcurrently (bracket_ (waitQSem sem) (signalQSem sem) . action) items

partitionBalanced :: Int -> [a] -> [[a]]
partitionBalanced buckets items
  | buckets <= 1 = [items | not (null items)]
  | null items = []
  | otherwise = go baseCount remainder items
  where
    total = length items
    effective = min buckets total
    (baseCount, remainder) = total `divMod` effective
    go _ _ [] = []
    go base remCount rest =
      let size = base + extra remCount
          (chunk, remaining) = splitAt size rest
       in chunk : go base (max 0 (remCount - 1)) remaining
    extra n
      | n > 0 = 1
      | otherwise = 0
