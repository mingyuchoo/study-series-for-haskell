{-# LANGUAGE OverloadedStrings #-}

module Domain.UserModel
  ( User (..)
  ) where

import Data.Aeson
  ( FromJSON (..)
  , ToJSON (..)
  , object
  , withObject
  , (.!=)
  , (.:)
  , (.:?)
  , (.=)
  )
import Data.Text qualified as T

data User = User
  { userId   :: Maybe Int
  , userName :: T.Text
  }
  deriving (Show)

instance ToJSON User where
  toJSON (User i n) = object ["id" .= i, "name" .= n]

instance FromJSON User where
  parseJSON = withObject "User" $ \v ->
    User
      <$> v .:? "id" .!= Nothing
      <*> v .: "name"
