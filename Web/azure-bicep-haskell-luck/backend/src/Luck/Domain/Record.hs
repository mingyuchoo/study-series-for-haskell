module Luck.Domain.Record
    ( DailyRecord (..)
    ) where

import           Data.Text (Text)
import           Data.Time (Day)

data DailyRecord = DailyRecord
  { drDate      :: Day
  , drCompleted :: [Text]
  , drNote      :: Maybe Text
  }
  deriving stock (Show, Eq)
