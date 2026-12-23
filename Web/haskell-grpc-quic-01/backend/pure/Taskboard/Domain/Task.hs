module Taskboard.Domain.Task (
    DomainError (..),
    errorMessage,
    Timestamp (..),
    TaskId,
    parseTaskId,
    taskIdText,
    TaskTitle,
    parseTitle,
    titleText,
    maxTitleChars,
    TaskStatus (..),
    parseStatus,
    Task (..),
    TaskEvent (..),
) where

import Data.Char (isAlphaNum, isAscii, isControl)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Word (Word32)
import Taskboard.Kernel (TaskStatus (..), statusFromName)

data DomainError
    = EmptyTitle
    | TitleTooLong {limit :: !Int, actualLength :: !Int}
    | ControlCharacterInTitle
    | InvalidId
    | InvalidSession
    | UnknownStatus
    | VersionConflict {expected :: !Word32, actual :: !Word32}
    | VersionExhaustedError
    deriving stock (Eq, Show)

errorMessage :: DomainError -> Text
errorMessage = \case
    EmptyTitle -> "제목을 입력해 주세요"
    TitleTooLong{..} -> "제목은 " <> shown limit <> "자 이하여야 합니다 (현재 " <> shown actualLength <> "자)"
    ControlCharacterInTitle -> "제목에 제어 문자를 사용할 수 없습니다"
    InvalidId -> "작업 ID가 올바르지 않습니다"
    InvalidSession -> "세션이 올바르지 않습니다"
    UnknownStatus -> "알 수 없는 작업 상태입니다"
    VersionConflict{..} ->
        "다른 곳에서 먼저 수정되었습니다 (요청 버전 " <> shown expected <> ", 현재 버전 " <> shown actual <> ")"
    VersionExhaustedError -> "이 작업은 더 이상 수정할 수 없습니다"
  where
    shown :: (Show a) => a -> Text
    shown = T.pack . show

-- | Unix epoch 기준 밀리초.
newtype Timestamp = Timestamp Int64
    deriving newtype (Eq, Ord, Show)

-- | 생성자를 숨겨 'parseTaskId'를 거친 값만 존재하게 합니다.
newtype TaskId = TaskId Text
    deriving newtype (Eq, Ord, Show)

parseTaskId :: Text -> Either DomainError TaskId
parseTaskId raw
    | T.null raw || T.length raw > 64 || not (T.all allowed raw) = Left InvalidId
    | otherwise = Right (TaskId raw)
  where
    allowed c = isAscii c && (isAlphaNum c || c == '-')

taskIdText :: TaskId -> Text
taskIdText (TaskId raw) = raw

newtype TaskTitle = TaskTitle Text
    deriving newtype (Eq, Show)

maxTitleChars :: Int
maxTitleChars = 100

parseTitle :: Text -> Either DomainError TaskTitle
parseTitle raw
    | T.null title = Left EmptyTitle
    | size > maxTitleChars = Left TitleTooLong{limit = maxTitleChars, actualLength = size}
    | T.any isControl title = Left ControlCharacterInTitle
    | otherwise = Right (TaskTitle title)
  where
    title = T.strip raw
    size = T.length title

titleText :: TaskTitle -> Text
titleText (TaskTitle title) = title

parseStatus :: Text -> Either DomainError TaskStatus
parseStatus = maybe (Left UnknownStatus) Right . statusFromName

data Task = Task
    { id :: !TaskId
    , title :: !TaskTitle
    , status :: !TaskStatus
    , createdBy :: !Text
    , createdAt :: !Timestamp
    , updatedAt :: !Timestamp
    , version :: !Word32
    }
    deriving stock (Eq, Show)

data TaskEvent
    = Created !Task
    | Updated !Task
    | Deleted !TaskId
    deriving stock (Eq, Show)
