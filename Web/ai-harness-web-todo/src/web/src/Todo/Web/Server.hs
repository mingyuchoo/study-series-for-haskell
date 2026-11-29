{-# LANGUAGE OverloadedStrings #-}

module Todo.Web.Server
  ( application
  ) where

import Control.Monad (void)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LazyByteString
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Encoding
import Data.Text.Lazy.Encoding qualified as LazyEncoding
import Data.Time (getCurrentTime, utctDay)
import Database.SQLite.Simple (Connection)
import Lucid (Html, renderText)
import Network.HTTP.Types
  ( HeaderName
  , Status
  , hContentType
  , hLocation
  , parseQuery
  , status200
  , status303
  , status400
  , status403
  , status404
  , status405
  , status409
  , status413
  )
import Network.Wai
  ( Application
  , Request
  , RequestBodyLength (..)
  , Response
  , pathInfo
  , queryString
  , requestBodyLength
  , requestHeaders
  , requestMethod
  , responseLBS
  , strictRequestBody
  )
import Todo.Core.Filter (SortOrder (..))
import Todo.Core.Status (allowedTransitions)
import Todo.Core.Types (Todo (..), TodoId (..))
import Todo.Core.UseCase
  ( UseCaseError (..)
  , addTodo
  , changeStatus
  , deleteTodo
  , getTodo
  , listTodos
  , updateTodo
  )
import Todo.Store.Sqlite (runSqlite)
import Todo.Web.Form
  ( FormError
  , parseNewTodo
  , parsePatch
  , parseStatusChange
  , renderFormError
  )
import Todo.Web.Route
  ( ListQuery (..)
  , Route (..)
  , isWriteRoute
  , listFilter
  , parseRoute
  , renderRouteError
  )
import Todo.Web.Security (checkFetchSite, renderFetchSiteRejection)
import Todo.Web.View
  ( deleteConfirmSection
  , filterBar
  , messageSection
  , page
  , todoDetailSection
  , todoListSection
  )

maxBodyBytes :: Word
maxBodyBytes = 64 * 1024

application :: Connection -> Application
application conn request respond =
  case parseRoute (decodeUtf8Lenient (requestMethod request)) (pathInfo request) (queryText request) of
    Left err ->
      respond (messageResponse status400 "요청을 이해하지 못했습니다" (renderRouteError err))
    Right route
      | isWriteRoute route -> guardOrigin route
      | otherwise -> handle conn request route >>= respond
 where
  guardOrigin route =
    case checkFetchSite (headerText "sec-fetch-site" request) of
      Left rejection ->
        respond
          ( messageResponse
              status403
              "변경하지 않았습니다"
              (renderFetchSiteRejection rejection)
          )
      Right () -> handle conn request route >>= respond

handle :: Connection -> Request -> Route -> IO Response
handle conn request route = case route of
  ListRoute query -> do
    todos <- runSqlite conn (listTodos (listFilter query) ByDueDate)
    pure
      ( htmlResponse
          status200
          "할 일"
          (todoListSection (filterBar (queryStatus query) (queryShowAll query)) todos)
      )
  DetailRoute rawId -> withTodo rawId (pure . detailResponse)
  DeleteFormRoute rawId ->
    withTodo rawId (pure . htmlResponse status200 "삭제 확인" . deleteConfirmSection)
  CreateRoute -> withForm $ \fields -> do
    now <- getCurrentTime
    case parseNewTodo now (utctDay now) fields of
      Left err -> pure (formErrorResponse err)
      Right newTodo -> do
        todo <- runSqlite conn (addTodo newTodo)
        pure (redirectTo (detailPath (todoId todo)))
  EditRoute rawId -> withForm $ \fields -> do
    now <- getCurrentTime
    case parsePatch fields of
      Left err -> pure (formErrorResponse err)
      Right patch -> do
        result <- runSqlite conn (updateTodo now patch (TodoId rawId))
        pure (afterChange rawId (void result))
  StatusRoute rawId -> withForm $ \fields -> do
    now <- getCurrentTime
    case parseStatusChange fields of
      Left err -> pure (formErrorResponse err)
      Right target -> do
        result <- runSqlite conn (changeStatus now target (TodoId rawId))
        pure (afterChange rawId (void result))
  DeleteRoute rawId -> withForm $ \_ -> do
    result <- runSqlite conn (deleteTodo (TodoId rawId))
    pure $ case result of
      Left err -> useCaseResponse err
      Right () -> redirectTo "/"
  MethodMismatch ->
    pure (messageResponse status405 "허용되지 않은 요청" "그 방식으로는 받지 않습니다.")
  UnknownRoute ->
    pure (messageResponse status404 "할 일" "그런 화면이 없습니다.")
 where
  withTodo rawId continue = do
    result <- runSqlite conn (getTodo (TodoId rawId))
    either (pure . useCaseResponse) continue result

  afterChange rawId result = case result of
    Left err -> useCaseResponse err
    Right () -> redirectTo (detailPath (TodoId rawId))

  withForm continue = do
    body <- readFormBody request
    either pure continue body

  detailResponse todo =
    htmlResponse
      status200
      "할 일"
      (todoDetailSection (allowedTransitions (todoStatus todo)) todo)

readFormBody :: Request -> IO (Either Response [(Text, Text)])
readFormBody request = case requestBodyLength request of
  KnownLength len
    | len > fromIntegral maxBodyBytes ->
        pure (Left (messageResponse status413 "받지 않았습니다" "보낸 내용이 너무 큽니다."))
  _ -> do
    body <- strictRequestBody request
    let strict = LazyByteString.toStrict (LazyByteString.take (fromIntegral maxBodyBytes + 1) body)
    if fromIntegral (LazyByteString.length body) > maxBodyBytes
      then pure (Left (messageResponse status413 "받지 않았습니다" "보낸 내용이 너무 큽니다."))
      else
        pure
          ( Right
              [ (decodeUtf8Lenient key, maybe "" decodeUtf8Lenient value)
              | (key, value) <- parseQuery strict
              ]
          )


useCaseResponse :: UseCaseError -> Response
useCaseResponse err = case err of
  TodoNotFound _ -> messageResponse status404 "할 일" "그런 할 일이 없습니다."
  InvalidTransition _ _ ->
    messageResponse status409 "바꾸지 않았습니다" "지금 상태에서는 할 수 없는 변경입니다."

formErrorResponse :: FormError -> Response
formErrorResponse err = messageResponse status400 "저장하지 않았습니다" (renderFormError err)

redirectTo :: ByteString -> Response
redirectTo location = responseLBS status303 [(hLocation, location)] mempty

detailPath :: TodoId -> ByteString
detailPath (TodoId n) = "/todos/" <> Encoding.encodeUtf8 (tshow n)

messageResponse :: Status -> Text -> Text -> Response
messageResponse status title message =
  htmlResponse status title (messageSection message)

htmlResponse :: Status -> Text -> Html () -> Response
htmlResponse status title body =
  responseLBS
    status
    [(hContentType, "text/html; charset=utf-8")]
    (LazyEncoding.encodeUtf8 (renderText (page title body)))


queryText :: Request -> [(Text, Maybe Text)]
queryText request =
  [(decodeUtf8Lenient key, fmap decodeUtf8Lenient value) | (key, value) <- queryString request]

headerText :: HeaderName -> Request -> Maybe Text
headerText name request = fmap decodeUtf8Lenient (lookup name (requestHeaders request))

decodeUtf8Lenient :: ByteString -> Text
decodeUtf8Lenient = Encoding.decodeUtf8With (\_ _ -> Just '\xFFFD')

tshow :: Int -> Text
tshow = Text.pack . show
