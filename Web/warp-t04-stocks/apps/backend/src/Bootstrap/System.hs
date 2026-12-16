module Bootstrap.System
  ( mkCachedClock
  , randomSeeds
  , systemClock
  ) where

import Application.Clock (Clock (..))
import Application.Market.Roles (SeedSource (..))

import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Text qualified as T
import Data.Time.Clock (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Data.Word (Word64)

import GHC.Clock (getMonotonicTimeNSec)

import System.Random (randomIO)

systemClock :: Clock
systemClock = Clock {currentTimestamp = formatCurrentTimestamp}

mkCachedClock :: IO Clock
mkCachedClock = do
  nowNs <- getMonotonicTimeNSec
  initial <- formatCurrentTimestamp
  cache <- newIORef (nowNs, initial)
  pure Clock {currentTimestamp = cachedTimestamp cache}

cachedTimestamp :: IORef (Word64, T.Text) -> IO T.Text
cachedTimestamp cache = do
  nowNs <- getMonotonicTimeNSec
  (recordedNs, formatted) <- readIORef cache
  case nowNs >= recordedNs && nowNs - recordedNs < clockCacheWindowNs of
    True -> pure formatted
    False -> do
      fresh <- formatCurrentTimestamp
      writeIORef cache (nowNs, fresh)
      pure fresh

clockCacheWindowNs :: Word64
clockCacheWindowNs = 50000000

formatCurrentTimestamp :: IO T.Text
formatCurrentTimestamp = T.pack . iso8601Show <$> getCurrentTime

randomSeeds :: SeedSource
randomSeeds = SeedSource {nextSeed = randomIO}
