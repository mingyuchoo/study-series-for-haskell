module Luck.Web.Dto
    ( checklistItemToAdmin
    , checklistItemToCatalog
    , recordToDTO
    , userRowToDTO
    ) where

import           Luck.Domain.Checklist (ChecklistItem (..), sanitize, total)
import           Luck.Domain.Record    (DailyRecord (..))
import           Luck.Repository.User  (UserRow (..))
import           Luck.Types.Checklist  (AdminCatalogItem (..), CatalogItem (..))
import           Luck.Types.Record     (RecordDTO (..))
import           Luck.Types.User       (UserDTO (..))

userRowToDTO :: UserRow -> UserDTO
userRowToDTO UserRow {..} =
  UserDTO
    { udId = urId
    , udEmail = urEmail
    , udDisplayName = urDisplayName
    , udBio = urBio
    , udTimezone = urTimezone
    , udIsAdmin = urIsAdmin
    , udCreatedAt = urCreatedAt
    , udThemeKey = urThemeKey
    }

checklistItemToCatalog :: ChecklistItem -> CatalogItem
checklistItemToCatalog ChecklistItem {..} = CatalogItem chKey chLabel

checklistItemToAdmin :: ChecklistItem -> AdminCatalogItem
checklistItemToAdmin ChecklistItem {..} = AdminCatalogItem chKey chLabel chActive

recordToDTO :: [ChecklistItem] -> DailyRecord -> RecordDTO
recordToDTO cat DailyRecord {..} =
  RecordDTO drDate (sanitize cat drCompleted) drNote (total cat)
