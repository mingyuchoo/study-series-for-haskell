{-# LANGUAGE DeriveAnyClass #-}

module Luck.Types.Common
    ( MessageResp (..)
    , jsonOpts
    ) where

import           Data.Aeson
import           Data.Char    (toLower)
import           Data.Text    (Text)
import           GHC.Generics (Generic)

jsonOpts :: String -> Options
jsonOpts prefix =
  defaultOptions
    { fieldLabelModifier = lowerFirst . drop (length prefix)
    , omitNothingFields = True
    }
  where
    lowerFirst []       = []
    lowerFirst (c : cs) = toLower c : cs

newtype MessageResp = MessageResp {message :: Text}
  deriving stock (Show, Generic)
  deriving anyclass (ToJSON, FromJSON)
