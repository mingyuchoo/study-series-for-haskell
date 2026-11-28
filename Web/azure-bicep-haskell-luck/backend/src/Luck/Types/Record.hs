module Luck.Types.Record
    ( RecordDTO (..)
    , RecordUpdate (..)
    ) where

import           Data.Aeson
import           Data.Text         (Text)
import           Data.Time         (Day)
import           GHC.Generics      (Generic)
import           Luck.Types.Common (jsonOpts)

data RecordDTO = RecordDTO
  { rdDate      :: Day
  , rdCompleted :: [Text]
  , rdNote      :: Maybe Text
  , rdTotal     :: Int
  }
  deriving stock (Show, Generic)

instance ToJSON RecordDTO where
  toJSON = genericToJSON (jsonOpts "rd")

instance FromJSON RecordDTO where
  parseJSON = genericParseJSON (jsonOpts "rd")

data RecordUpdate = RecordUpdate
  { ruCompleted :: [Text]
  , ruNote      :: Maybe Text
  }
  deriving stock (Show, Generic)

instance FromJSON RecordUpdate where
  parseJSON = genericParseJSON (jsonOpts "ru")

instance ToJSON RecordUpdate where
  toJSON = genericToJSON (jsonOpts "ru")
