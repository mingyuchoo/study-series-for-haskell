module Bootstrap.System
  ( randomSeeds
  , systemClock
  ) where

import Application.Clock (Clock (..))
import Application.Market.Roles (SeedSource (..))

import Data.Text qualified as T
import Data.Time.Clock (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)

import System.Random (randomIO)

systemClock :: Clock
systemClock = Clock {currentTimestamp = T.pack . iso8601Show <$> getCurrentTime}

randomSeeds :: SeedSource
randomSeeds = SeedSource {nextSeed = randomIO}
