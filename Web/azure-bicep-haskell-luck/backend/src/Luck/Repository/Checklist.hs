module Luck.Repository.Checklist
    ( deleteItem
    , insertItem
    , listAllItems
    , listItems
    , setActive
    , updateItem
    ) where

import           Control.Exception          (try)
import           Data.Pool                  (Pool)
import           Data.Text                  (Text)
import           Database.PostgreSQL.Simple
import           Luck.DB                    (withConn)
import           Luck.Domain.Checklist      (ChecklistItem (..))
import           Luck.Error                 (DomainError (..))

listItems :: Pool Connection -> IO [ChecklistItem]
listItems pool = withConn pool $ \c -> do
  rows <-
    query_
      c
      "SELECT key, label, active FROM checklist_items WHERE active ORDER BY sort_order, key"
  pure (map toItem rows)

listAllItems :: Pool Connection -> IO [ChecklistItem]
listAllItems pool = withConn pool $ \c -> do
  rows <-
    query_
      c
      "SELECT key, label, active FROM checklist_items ORDER BY sort_order, key"
  pure (map toItem rows)

insertItem :: Pool Connection -> Text -> IO (Either DomainError ChecklistItem)
insertItem pool label = withConn pool $ \c -> do
  res <-
    try $
      query
        c
        "INSERT INTO checklist_items (key, label, sort_order, active)\
        \ SELECT\
        \   'd' || (COALESCE(MAX((substring(key from '^d([0-9]+)$'))::int), 0) + 1),\
        \   ?,\
        \   COALESCE(MAX(sort_order), 0) + 1,\
        \   true\
        \ FROM checklist_items\
        \ RETURNING key, label, active"
        (Only label)
  case res of
    Left e
      | sqlState e == "23505" -> pure (Left (Conflict "key 생성 충돌이 발생했습니다. 다시 시도하세요."))
      | otherwise -> pure (Left (InternalError "항목 추가 중 오류가 발생했습니다."))
    Right (row : _) -> pure (Right (toItem row))
    Right [] -> pure (Left (InternalError "항목 추가에 실패했습니다."))

updateItem :: Pool Connection -> Text -> Text -> IO (Maybe ChecklistItem)
updateItem pool key label = withConn pool $ \c -> do
  rows <-
    query
      c
      "UPDATE checklist_items SET label = ? WHERE key = ? RETURNING key, label, active"
      (label, key)
  pure (toMaybe rows)

setActive :: Pool Connection -> Text -> Bool -> IO (Maybe ChecklistItem)
setActive pool key active = withConn pool $ \c -> do
  rows <-
    query
      c
      "UPDATE checklist_items SET active = ? WHERE key = ? RETURNING key, label, active"
      (active, key)
  pure (toMaybe rows)

deleteItem :: Pool Connection -> Text -> IO Bool
deleteItem pool key = withConn pool $ \c -> do
  n <- execute c "DELETE FROM checklist_items WHERE key = ?" (Only key)
  pure (n > 0)

toItem :: (Text, Text, Bool) -> ChecklistItem
toItem (k, l, a) = ChecklistItem k l a

toMaybe :: [(Text, Text, Bool)] -> Maybe ChecklistItem
toMaybe (row : _) = Just (toItem row)
toMaybe []        = Nothing
