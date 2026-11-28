module Luck.Repository.Record
    ( getRecord
    , getRecordsBetween
    , upsertRecord
    ) where

import           Data.Pool                           (Pool)
import           Data.Text                           (Text)
import           Data.Time                           (Day)
import           Data.UUID                           (UUID)
import           Database.PostgreSQL.Simple
import           Database.PostgreSQL.Simple.Newtypes (Aeson (..))
import           Luck.DB                             (withConn)
import           Luck.Domain.Record                  (DailyRecord (..))

getRecord :: Pool Connection -> UUID -> Day -> IO (Maybe DailyRecord)
getRecord pool uid d = withConn pool $ \c -> do
  rows <-
    query
      c
      "SELECT record_date, completed, note FROM daily_records\
      \ WHERE user_id = ? AND record_date = ?"
      (uid, d)
  pure (fmap toRecord (listToMaybe' rows))

getRecordsBetween :: Pool Connection -> UUID -> Day -> Day -> IO [DailyRecord]
getRecordsBetween pool uid from to = withConn pool $ \c -> do
  rows <-
    query
      c
      "SELECT record_date, completed, note FROM daily_records\
      \ WHERE user_id = ? AND record_date BETWEEN ? AND ?\
      \ ORDER BY record_date"
      (uid, from, to)
  pure (map toRecord rows)

upsertRecord
  :: Pool Connection -> UUID -> Day -> [Text] -> Maybe Text -> IO DailyRecord
upsertRecord pool uid d completed note = withConn pool $ \c -> do
  rows <-
    query
      c
      "INSERT INTO daily_records (user_id, record_date, completed, note, updated_at)\
      \ VALUES (?, ?, ?, ?, now())\
      \ ON CONFLICT (user_id, record_date)\
      \ DO UPDATE SET completed = EXCLUDED.completed, note = EXCLUDED.note, updated_at = now()\
      \ RETURNING record_date, completed, note"
      (uid, d, Aeson completed, note)
  pure $ case rows of
    (row : _) -> toRecord row
    []        -> DailyRecord d completed note

toRecord :: (Day, Aeson [Text], Maybe Text) -> DailyRecord
toRecord (rd, Aeson cs, note) = DailyRecord rd cs note

listToMaybe' :: [a] -> Maybe a
listToMaybe' []      = Nothing
listToMaybe' (x : _) = Just x
