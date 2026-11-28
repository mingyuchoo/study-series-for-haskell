module Luck.Types.Checklist
    (
      AdminCatalogItem (..)
    , CatalogItem (..)
    , ChecklistActiveReq (..)
    , ChecklistCreateReq (..)
    , ChecklistUpdateReq (..)
    ) where

import           Data.Aeson
import           Data.Text         (Text)
import           GHC.Generics      (Generic)
import           Luck.Types.Common (jsonOpts)

data CatalogItem = CatalogItem
  { ciKey   :: Text
  , ciLabel :: Text
  }
  deriving stock (Show, Generic)

instance ToJSON CatalogItem where
  toJSON = genericToJSON (jsonOpts "ci")

instance FromJSON CatalogItem where
  parseJSON = genericParseJSON (jsonOpts "ci")

data AdminCatalogItem = AdminCatalogItem
  { acKey    :: Text
  , acLabel  :: Text
  , acActive :: Bool
  }
  deriving stock (Show, Generic)

instance ToJSON AdminCatalogItem where
  toJSON = genericToJSON (jsonOpts "ac")

instance FromJSON AdminCatalogItem where
  parseJSON = genericParseJSON (jsonOpts "ac")

newtype ChecklistCreateReq = ChecklistCreateReq
  { ccLabel :: Text
  }
  deriving stock (Show, Generic)

instance FromJSON ChecklistCreateReq where
  parseJSON = genericParseJSON (jsonOpts "cc")

instance ToJSON ChecklistCreateReq where
  toJSON = genericToJSON (jsonOpts "cc")

newtype ChecklistUpdateReq = ChecklistUpdateReq
  { cuLabel :: Text
  }
  deriving stock (Show, Generic)

instance FromJSON ChecklistUpdateReq where
  parseJSON = genericParseJSON (jsonOpts "cu")

instance ToJSON ChecklistUpdateReq where
  toJSON = genericToJSON (jsonOpts "cu")

newtype ChecklistActiveReq = ChecklistActiveReq
  { caActive :: Bool
  }
  deriving stock (Show, Generic)

instance FromJSON ChecklistActiveReq where
  parseJSON = genericParseJSON (jsonOpts "ca")

instance ToJSON ChecklistActiveReq where
  toJSON = genericToJSON (jsonOpts "ca")
