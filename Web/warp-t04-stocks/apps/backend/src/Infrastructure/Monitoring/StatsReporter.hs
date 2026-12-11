module Infrastructure.Monitoring.StatsReporter
  ( RuntimeStats (..)
  , formatRuntimeStats
  , withStatsReporter
  ) where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Exception (bracket)
import Control.Monad (forever)

import Infrastructure.Concurrent (trySync)
import Infrastructure.Database.Footprint (DatabaseFootprint (..))

import Numeric (showFFloat)

import System.IO (hPutStrLn, stderr)

data RuntimeStats = RuntimeStats
  { statsFootprint :: !DatabaseFootprint
  , statsActiveMarkets :: !Int
  }
  deriving stock (Eq, Show)

withStatsReporter :: Int -> IO RuntimeStats -> IO a -> IO a
withStatsReporter intervalSeconds sample action
  | intervalSeconds <= 0 = action
  | otherwise = bracket (forkIO report) killThread (const action)
  where
    report = forever $ do
      threadDelay (intervalSeconds * 1000000)
      trySync sample >>= either reportFailure (hPutStrLn stderr . formatRuntimeStats)
    reportFailure err = hPutStrLn stderr ("stats unavailable: " <> show err)

formatRuntimeStats :: RuntimeStats -> String
formatRuntimeStats stats =
  unwords
    [ "stats"
    , "db=" <> megabytes (footprintFileBytes footprint)
    , "free=" <> megabytes (footprintFreeBytes footprint)
    , "wal=" <> megabytes (footprintWalBytes footprint)
    , "active_markets=" <> show (statsActiveMarkets stats)
    ]
  where
    footprint = statsFootprint stats

megabytes :: Integer -> String
megabytes bytes = showFFloat (Just 1) (fromIntegral bytes / (1024 * 1024) :: Double) "MB"
