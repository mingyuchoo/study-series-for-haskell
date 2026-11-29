{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Web.Route
  ( ListQuery (..)
  , Route (..)
  , RouteError (..)
  , emptyListQuery
  , isWriteRoute
  , listFilter
  , parseRoute
  , renderRouteError
  ) where

import Data.Char qualified as Char
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Text.Read (readMaybe)
import Todo.Core.Filter (TodoFilter (..), emptyFilter, resolveStatusFilter)
import Todo.Core.Types (ListId, Status, Tag, statusFromName)
import Todo.Core.Validation (ValidationError, mkListId, mkTags, renderValidationError)

data Route = ListRoute ListQuery
           | DetailRoute Int
           | DeleteFormRoute Int
           | CreateRoute
           | EditRoute Int
           | StatusRoute Int
           | DeleteRoute Int
           | MethodMismatch
           | UnknownRoute
  deriving stock (Eq, Show)

isWriteRoute :: Route -> Bool
isWriteRoute route = case route of
  CreateRoute       -> True
  EditRoute _       -> True
  StatusRoute _     -> True
  DeleteRoute _     -> True
  ListRoute _       -> False
  DetailRoute _     -> False
  DeleteFormRoute _ -> False
  MethodMismatch    -> False
  UnknownRoute      -> False

data ListQuery = ListQuery
  { queryStatus  :: Maybe Status
  , queryShowAll :: Bool
  , queryTags    :: Set Tag
  , queryListId  :: Maybe ListId
  }
  deriving stock (Eq, Show)

emptyListQuery :: ListQuery
emptyListQuery =
  ListQuery
    { queryStatus = Nothing
    , queryShowAll = False
    , queryTags = Set.empty
    , queryListId = Nothing
    }

data RouteError = UnknownStatusName Text
                | InvalidQueryValue ValidationError
  deriving stock (Eq, Show)

parseRoute :: Text -> [Text] -> [(Text, Maybe Text)] -> Either RouteError Route
parseRoute method path params = case path of
  [] -> onGet (ListRoute <$> parseListQuery params)
  ["todos"]
    | isGet -> ListRoute <$> parseListQuery params
    | isPost -> pure CreateRoute
    | otherwise -> pure MethodMismatch
  ["todos", rawId] -> withTodoId rawId (onGet . pure . DetailRoute)
  ["todos", rawId, "edit"] -> withTodoId rawId (onPost . pure . EditRoute)
  ["todos", rawId, "status"] -> withTodoId rawId (onPost . pure . StatusRoute)
  ["todos", rawId, "delete"] ->
    withTodoId rawId $ \todoId ->
      if isGet
        then pure (DeleteFormRoute todoId)
        else
          if isPost
            then pure (DeleteRoute todoId)
            else pure MethodMismatch
  _ -> pure UnknownRoute
 where
  isGet = method == "GET"
  isPost = method == "POST"

  onGet action = if isGet then action else pure MethodMismatch
  onPost action = if isPost then action else pure MethodMismatch

  withTodoId raw continue = maybe (pure UnknownRoute) continue (readTodoId raw)

parseListQuery :: [(Text, Maybe Text)] -> Either RouteError ListQuery
parseListQuery params = do
  status <- traverse parseStatus (lookupNonEmpty "status" params)
  tags <- first InvalidQueryValue (mkTags (lookupAll "tag" params))
  listId <- first InvalidQueryValue (traverse mkListId (lookupNonEmpty "list" params))
  pure
    ListQuery
      { queryStatus = status
      , queryShowAll = isFlagSet "all" params
      , queryTags = tags
      , queryListId = listId
      }

listFilter :: ListQuery -> TodoFilter
listFilter query =
  emptyFilter
    { filterStatus = resolveStatusFilter (queryStatus query) (queryShowAll query)
    , filterTags = queryTags query
    , filterListId = queryListId query
    }

renderRouteError :: RouteError -> Text
renderRouteError err = case err of
  UnknownStatusName name            -> "알 수 없는 상태입니다: " <> name
  InvalidQueryValue validationError -> renderValidationError validationError


parseStatus :: Text -> Either RouteError Status
parseStatus raw = maybe (Left (UnknownStatusName raw)) Right (statusFromName raw)

lookupNonEmpty :: Text -> [(Text, Maybe Text)] -> Maybe Text
lookupNonEmpty key params =
  case [value | (k, Just value) <- params, k == key, not (T.null value)] of
    (value : _) -> Just value
    []          -> Nothing

lookupAll :: Text -> [(Text, Maybe Text)] -> [Text]
lookupAll key params =
  [value | (k, Just value) <- params, k == key, not (T.null value)]

isFlagSet :: Text -> [(Text, Maybe Text)] -> Bool
isFlagSet key params =
  case [value | (k, value) <- params, k == key] of
    []               -> False
    (Nothing : _)    -> True
    (Just value : _) -> value `notElem` ["0", "false"]

readTodoId :: Text -> Maybe Int
readTodoId raw
  | T.null raw = Nothing
  | not (T.all Char.isDigit raw) = Nothing
  | otherwise = readMaybe (T.unpack raw)

first :: (a -> c) -> Either a b -> Either c b
first f = either (Left . f) Right
