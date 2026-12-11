module Infrastructure.Database.ShardedWriter
  ( ShardedWriter
  , withShardedWriter
  , writerForKey
  ) where

import Data.Vector qualified as V

import Infrastructure.Database.GroupCommitWriter
  ( GroupCommitWriter
  , withGroupCommitWriter
  )
import Infrastructure.Database.MarketShards (MarketShard (..), MarketShards, shardList)

import Numeric.Natural (Natural)

newtype ShardedWriter = ShardedWriter (V.Vector GroupCommitWriter)

withShardedWriter :: MarketShards -> Natural -> (ShardedWriter -> IO a) -> IO a
withShardedWriter shards capacity useWriter = go [] (shardList shards)
  where
    go started [] = useWriter (ShardedWriter (V.fromList (reverse started)))
    go started (shard : rest) =
      withGroupCommitWriter
        (shardDatabase shard)
        capacity
        (\writer -> go (writer : started) rest)

writerForKey :: ShardedWriter -> Int -> GroupCommitWriter
writerForKey (ShardedWriter writers) key = writers V.! (key `mod` V.length writers)
