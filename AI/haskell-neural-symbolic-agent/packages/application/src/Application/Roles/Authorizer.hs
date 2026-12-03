module Application.Roles.Authorizer
  ( Authorizer (..)
  ) where

import Data.Text (Text)

newtype Authorizer m = Authorizer
  { openUrl :: Text -> m (Either Text ())
  }
