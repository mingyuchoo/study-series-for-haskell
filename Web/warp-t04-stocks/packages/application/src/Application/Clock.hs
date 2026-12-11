module Application.Clock
  ( Clock (..)
  ) where

import Data.Text qualified as T

newtype Clock = Clock
  { currentTimestamp :: IO T.Text
  }
