module Luck.Types.Auth
    (
      AuthUser (..)
    , AuthResp (..)
    , LoginReq (..)
    , SignupReq (..)
    , VerifyReq (..)
    ) where

import           Data.Aeson
import           Data.Text         (Text)
import           Data.UUID         (UUID)
import           GHC.Generics      (Generic)
import           Luck.Types.Common (jsonOpts)
import           Luck.Types.User   (UserDTO)
import           Servant.Auth.JWT  (FromJWT, ToJWT)

data AuthUser = AuthUser
  { auId    :: UUID
  , auEmail :: Text
  }
  deriving stock (Show, Eq, Generic)

instance ToJSON AuthUser where
  toJSON = genericToJSON (jsonOpts "au")

instance FromJSON AuthUser where
  parseJSON = genericParseJSON (jsonOpts "au")

instance ToJWT AuthUser

instance FromJWT AuthUser

data SignupReq = SignupReq
  { srEmail       :: Text
  , srPassword    :: Text
  , srDisplayName :: Text
  }
  deriving stock (Show, Generic)

instance FromJSON SignupReq where
  parseJSON = genericParseJSON (jsonOpts "sr")

instance ToJSON SignupReq where
  toJSON = genericToJSON (jsonOpts "sr")

data VerifyReq = VerifyReq
  { veEmail :: Text
  , veCode  :: Text
  }
  deriving stock (Show, Generic)

instance FromJSON VerifyReq where
  parseJSON = genericParseJSON (jsonOpts "ve")

instance ToJSON VerifyReq where
  toJSON = genericToJSON (jsonOpts "ve")

data LoginReq = LoginReq
  { lrEmail    :: Text
  , lrPassword :: Text
  }
  deriving stock (Show, Generic)

instance FromJSON LoginReq where
  parseJSON = genericParseJSON (jsonOpts "lr")

instance ToJSON LoginReq where
  toJSON = genericToJSON (jsonOpts "lr")

data AuthResp = AuthResp
  { arToken :: Text
  , arUser  :: UserDTO
  }
  deriving stock (Show, Generic)

instance ToJSON AuthResp where
  toJSON = genericToJSON (jsonOpts "ar")

instance FromJSON AuthResp where
  parseJSON = genericParseJSON (jsonOpts "ar")
