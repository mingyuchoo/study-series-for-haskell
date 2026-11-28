{-# LANGUAGE RecordWildCards #-}

module Luck.Handler.Admin
    ( createItemH
    , deleteItemH
    , listItemsH
    , setActiveH
    , updateItemH
    ) where

import           Control.Monad.Except      (throwError)
import           Data.Text                 (Text)
import qualified Data.Text                 as T
import           Luck.App                  (AppM)
import           Luck.Authz                (requireAdmin)
import           Luck.Domain.Checklist     (validateChecklistLabel)
import           Luck.Error                (DomainError (..))
import           Luck.Handler.Util         (liftEither, note404, runDB)
import           Luck.Repository.Checklist
    ( deleteItem
    , insertItem
    , listAllItems
    , setActive
    , updateItem
    )
import           Luck.Types.Auth           (AuthUser)
import           Luck.Types.Checklist
    ( AdminCatalogItem
    , ChecklistActiveReq (..)
    , ChecklistCreateReq (..)
    , ChecklistUpdateReq (..)
    )
import           Luck.Types.Common         (MessageResp (..))
import           Luck.Web.Dto              (checklistItemToAdmin)
import           Luck.Web.Error            (toServerError)

listItemsH :: AuthUser -> AppM [AdminCatalogItem]
listItemsH u = do
  requireAdmin u
  map checklistItemToAdmin <$> runDB listAllItems

createItemH :: AuthUser -> ChecklistCreateReq -> AppM AdminCatalogItem
createItemH u ChecklistCreateReq {..} = do
  requireAdmin u
  let label = T.strip ccLabel
  liftEither (validateChecklistLabel label)
  item <- liftEither =<< runDB (\p -> insertItem p label)
  pure (checklistItemToAdmin item)

updateItemH :: AuthUser -> Text -> ChecklistUpdateReq -> AppM AdminCatalogItem
updateItemH u key ChecklistUpdateReq {..} = do
  requireAdmin u
  let label = T.strip cuLabel
  liftEither (validateChecklistLabel label)
  mItem <- runDB (\p -> updateItem p key label)
  checklistItemToAdmin <$> note404 "항목을 찾을 수 없습니다." mItem

setActiveH :: AuthUser -> Text -> ChecklistActiveReq -> AppM AdminCatalogItem
setActiveH u key ChecklistActiveReq {..} = do
  requireAdmin u
  mItem <- runDB (\p -> setActive p key caActive)
  checklistItemToAdmin <$> note404 "항목을 찾을 수 없습니다." mItem

deleteItemH :: AuthUser -> Text -> AppM MessageResp
deleteItemH u key = do
  requireAdmin u
  ok <- runDB (\p -> deleteItem p key)
  if ok
    then pure (MessageResp "삭제되었습니다.")
    else throwError (toServerError (NotFound "항목을 찾을 수 없습니다."))
