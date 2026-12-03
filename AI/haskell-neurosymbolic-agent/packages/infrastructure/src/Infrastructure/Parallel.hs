module Infrastructure.Parallel
  ( Parallel
  , sequential
  , offloadThreshold
  , create
  , defaultWorkerCount
  , workerCount
  , map
  , decodeLater
  ) where

import Control.Concurrent.Async qualified as Async
import Control.DeepSeq (force)
import Control.Exception (evaluate)
import Control.Parallel.Strategies (parListChunk, rseq, withStrategy)
import Data.Aeson (Value)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import GHC.Conc (getNumProcessors)
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Protocol.JsonLine qualified as JsonLine
import Prelude hiding (map)
import Prelude qualified

data Parallel
  = Sequential
  | Pool {workers :: Int, threshold :: Int}
  deriving stock (Eq, Show)

sequential :: Parallel
sequential = Sequential

maxWorkers :: Int
maxWorkers = 8

defaultWorkerCount :: IO Int
defaultWorkerCount = (\processors -> max 0 (min maxWorkers (processors - 1))) <$> getNumProcessors

offloadThreshold :: Int
offloadThreshold = 64 * 1024

create :: Int -> Int -> Parallel
create threshold workers
  | workers <= 0 = Sequential
  | otherwise = Pool {workers, threshold}

workerCount :: Parallel -> Int
workerCount = \case
  Sequential -> 0
  Pool {workers} -> workers

minItemsPerChunk :: Int
minItemsPerChunk = 32

chunksPerWorker :: Int
chunksPerWorker = 4

map :: Parallel -> (a -> b) -> [a] -> [b]
map parallel apply items = case parallel of
  Pool {workers}
    | count > minItemsPerChunk ->
        withStrategy
          (parListChunk (max minItemsPerChunk (count `div` (workers * chunksPerWorker))) rseq)
          (Prelude.map apply items)
  _ -> Prelude.map apply items
  where
    count = length items

decoded :: Either Error Value -> Either Error Value
decoded = \case
  Right value -> Right (force value)
  Left failure -> Left failure

decodeLater :: Scope -> Parallel -> ByteString -> IO (IO (Either Error Value))
decodeLater scope parallel line = case parallel of
  Pool {threshold}
    | ByteString.length line >= threshold ->
        Async.wait <$> Scope.async scope (evaluate (decoded (JsonLine.decode line)))
  _ -> pure <$> evaluate (JsonLine.decode line)
