module Import
  ( module Import
  ) where

import Foundation as Import
import Model as Import

import Database.Persist.Sql as Import (SqlBackend, SqlPersistT)
import Text.Hamlet as Import (hamletFile)
import Yesod.Core as Import hiding (Route (..))
import Yesod.Form as Import (ireq, runInputPost, textField)
import Yesod.Persist as Import

import Data.Text as Import (Text, pack, unpack)
import Data.Text qualified as T
import Data.Time as Import (UTCTime, getCurrentTime)
import Data.Time.Format (defaultTimeLocale, formatTime)

formatDate :: UTCTime -> String
formatDate = formatTime defaultTimeLocale "%Y.%m.%d"

formatDateTime :: UTCTime -> String
formatDateTime = formatTime defaultTimeLocale "%Y.%m.%d %H:%M"

formatIndex :: Int -> String
formatIndex n
  | n < 10 = '0' : show n
  | otherwise = show n

excerptText :: Int -> Text -> Text
excerptText maxLen txt
  | T.length normalized <= maxLen = normalized
  | otherwise = T.snoc (T.take maxLen normalized) '…'
  where
    normalized = T.unwords (T.words txt)
