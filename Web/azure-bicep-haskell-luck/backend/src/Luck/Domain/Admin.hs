module Luck.Domain.Admin
    ( AdminGrant (..)
    , adminGrant
    ) where

import           Data.Text (Text)
import qualified Data.Text as T

data AdminGrant = AdminGrant
  { agExplicit          :: Bool
  , agFirstUserFallback :: Bool
  }

adminGrant :: [Text] -> Text -> AdminGrant
adminGrant admins email =
  AdminGrant
    { agExplicit = T.toLower email `elem` admins
    , agFirstUserFallback = null admins
    }
