{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Api.Types
  ( ApiError (..)
  , NewTodoDto (..)
  , PatchTodoDto (..)
  , StatusDto (..)
  , TodoDto (..)
  , toTodoDto
  ) where

import Data.Aeson
  ( FromJSON (..)
  , ToJSON (..)
  , object
  , withObject
  , (.:!)
  , (.:)
  , (.:?)
  , (.=)
  )
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Time (Day, UTCTime)
import Todo.Core.Types
  ( ListId (..)
  , Tag (..)
  , Title (..)
  , Todo (..)
  , TodoId (..)
  , priorityName
  , statusName
  )

data TodoDto = TodoDto
  { dtoId        :: Int
  , dtoTitle     :: Text
  , dtoList      :: Text
  , dtoStatus    :: Text
  , dtoPriority  :: Text
  , dtoTags      :: [Text]
  , dtoDueOn     :: Maybe Day
  , dtoCreatedAt :: UTCTime
  , dtoUpdatedAt :: UTCTime
  }
  deriving stock (Eq, Show)

instance ToJSON TodoDto where
  toJSON dto =
    object
      [ "id" .= dtoId dto
      , "title" .= dtoTitle dto
      , "list" .= dtoList dto
      , "status" .= dtoStatus dto
      , "priority" .= dtoPriority dto
      , "tags" .= dtoTags dto
      , "dueOn" .= dtoDueOn dto
      , "createdAt" .= dtoCreatedAt dto
      , "updatedAt" .= dtoUpdatedAt dto
      ]

instance FromJSON TodoDto where
  parseJSON = withObject "TodoDto" $ \o ->
    TodoDto
      <$> o .: "id"
      <*> o .: "title"
      <*> o .: "list"
      <*> o .: "status"
      <*> o .: "priority"
      <*> o .: "tags"
      <*> o .:? "dueOn"
      <*> o .: "createdAt"
      <*> o .: "updatedAt"

data NewTodoDto = NewTodoDto
  { newDtoTitle    :: Text
  , newDtoList     :: Maybe Text
  , newDtoPriority :: Maybe Text
  , newDtoTags     :: Maybe [Text]
  , newDtoDueOn    :: Maybe Day
  }
  deriving stock (Eq, Show)

instance FromJSON NewTodoDto where
  parseJSON = withObject "NewTodoDto" $ \o ->
    NewTodoDto
      <$> o .: "title"
      <*> o .:? "list"
      <*> o .:? "priority"
      <*> o .:? "tags"
      <*> o .:? "dueOn"

instance ToJSON NewTodoDto where
  toJSON dto =
    object
      [ "title" .= newDtoTitle dto
      , "list" .= newDtoList dto
      , "priority" .= newDtoPriority dto
      , "tags" .= newDtoTags dto
      , "dueOn" .= newDtoDueOn dto
      ]

data PatchTodoDto = PatchTodoDto
  { patchDtoTitle    :: Maybe Text
  , patchDtoList     :: Maybe Text
  , patchDtoPriority :: Maybe Text
  , patchDtoTags     :: Maybe [Text]
  , patchDtoDueOn    :: Maybe (Maybe Day)
  }
  deriving stock (Eq, Show)

instance FromJSON PatchTodoDto where
  parseJSON = withObject "PatchTodoDto" $ \o ->
    PatchTodoDto
      <$> o .:? "title"
      <*> o .:? "list"
      <*> o .:? "priority"
      <*> o .:? "tags"
      <*> o .:! "dueOn"

instance ToJSON PatchTodoDto where
  toJSON dto =
    object
      [ "title" .= patchDtoTitle dto
      , "list" .= patchDtoList dto
      , "priority" .= patchDtoPriority dto
      , "tags" .= patchDtoTags dto
      , "dueOn" .= patchDtoDueOn dto
      ]

newtype StatusDto = StatusDto { statusDtoStatus :: Text }
  deriving stock (Eq, Show)

instance FromJSON StatusDto where
  parseJSON = withObject "StatusDto" $ \o -> StatusDto <$> o .: "status"

instance ToJSON StatusDto where
  toJSON dto = object ["status" .= statusDtoStatus dto]

data ApiError = ApiError
  { apiErrorCode    :: Text
  , apiErrorMessage :: Text
  }
  deriving stock (Eq, Show)

instance ToJSON ApiError where
  toJSON err =
    object
      [ "code" .= apiErrorCode err
      , "message" .= apiErrorMessage err
      ]

instance FromJSON ApiError where
  parseJSON = withObject "ApiError" $ \o ->
    ApiError <$> o .: "code" <*> o .: "message"

toTodoDto :: Todo -> TodoDto
toTodoDto todo =
  TodoDto
    { dtoId = unTodoId (todoId todo)
    , dtoTitle = unTitle (todoTitle todo)
    , dtoList = unListId (todoListId todo)
    , dtoStatus = statusName (todoStatus todo)
    , dtoPriority = priorityName (todoPriority todo)
    , dtoTags = map unTag (Set.toAscList (todoTags todo))
    , dtoDueOn = todoDueOn todo
    , dtoCreatedAt = todoCreatedAt todo
    , dtoUpdatedAt = todoUpdatedAt todo
    }
