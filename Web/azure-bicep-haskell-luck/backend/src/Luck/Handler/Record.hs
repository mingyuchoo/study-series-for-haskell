{-# LANGUAGE RecordWildCards #-}

module Luck.Handler.Record
    ( putRecordH
    , recordH
    , recordsH
    ) where

import           Control.Monad.Except      (throwError)
import           Data.Maybe                (fromMaybe)
import           Data.Time                 (Day)
import           Luck.App                  (AppM)
import           Luck.Domain.Checklist     (sanitize)
import           Luck.Domain.Record        (DailyRecord (..))
import           Luck.Error                (DomainError (..))
import           Luck.Handler.Util         (runDB)
import           Luck.Repository.Checklist (listItems)
import           Luck.Repository.Record    (getRecord, getRecordsBetween, upsertRecord)
import           Luck.Types.Auth           (AuthUser (..))
import           Luck.Types.Record         (RecordDTO, RecordUpdate (..))
import           Luck.Web.Dto              (recordToDTO)
import           Luck.Web.Error            (toServerError)

recordsH :: AuthUser -> Maybe Day -> Maybe Day -> AppM [RecordDTO]
recordsH u mFrom mTo =
  case (mFrom, mTo) of
    (Just from, Just to) -> do
      rows <- runDB (\p -> getRecordsBetween p (auId u) from to)
      toRecordDTOs rows
    _ -> throwError (toServerError (ValidationError "from, to 쿼리 파라미터가 필요합니다."))

recordH :: AuthUser -> Day -> AppM RecordDTO
recordH u d = do
  mrow <- runDB (\p -> getRecord p (auId u) d)
  toRecordDTO (fromMaybe (DailyRecord d [] Nothing) mrow)

putRecordH :: AuthUser -> Day -> RecordUpdate -> AppM RecordDTO
putRecordH u d RecordUpdate {..} = do
  cat <- runDB listItems
  saved <- runDB (\p -> upsertRecord p (auId u) d (sanitize cat ruCompleted) ruNote)
  pure (recordToDTO cat saved)

toRecordDTO :: DailyRecord -> AppM RecordDTO
toRecordDTO r = do
  cat <- runDB listItems
  pure (recordToDTO cat r)

toRecordDTOs :: [DailyRecord] -> AppM [RecordDTO]
toRecordDTOs rows = do
  cat <- runDB listItems
  pure (map (recordToDTO cat) rows)
