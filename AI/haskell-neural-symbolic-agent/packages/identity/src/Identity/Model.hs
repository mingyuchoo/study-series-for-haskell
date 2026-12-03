module Identity.Model
  ( Model (..)
  , ofAlias
  ) where

import Data.Text (Text)

data Model = Model
  { id :: Text
  , name :: Text
  }
  deriving stock (Eq, Show)

ofAlias :: Text -> Model
ofAlias alias = Model {id = alias, name = alias}
