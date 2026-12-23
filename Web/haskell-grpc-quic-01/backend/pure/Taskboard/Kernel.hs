{-| 작업 상태 전이의 핵심 규칙. 문자열이나 오류 메시지 없이 규칙만 담습니다.

Rust 판에서는 Verus가 이 규칙을 증명했습니다. 여기서는 같은 명세를 QuickCheck
속성(@test/PureSpec.hs@)으로 옮겨 경계값과 무작위 입력으로 검사합니다.
-}
module Taskboard.Kernel (
    TaskStatus (..),
    Revision (..),
    Transition (..),
    firstRevision,
    changeStatus,
    statusName,
    statusFromName,
) where

import Data.Int (Int64)
import Data.List (find)
import Data.Text (Text)
import Data.Word (Word32)

data TaskStatus = Todo | Doing | Done
    deriving stock (Eq, Show, Enum, Bounded)

-- | 작업에서 상태 전이와 함께 바뀌는 부분.
data Revision = Revision
    { status :: !TaskStatus
    , version :: !Word32
    , updatedAt :: !Int64
    -- ^ Unix epoch 기준 밀리초.
    }
    deriving stock (Eq, Show)

data Transition
    = -- | 이미 원하는 상태입니다.
      Unchanged
    | Changed !Revision
    | -- | 호출자가 본 버전이 현재 버전이 아닙니다.
      Conflict
    | -- | 버전을 더 늘릴 수 없습니다.
      VersionExhausted
    deriving stock (Eq, Show)

firstRevision :: Int64 -> Revision
firstRevision now = Revision{status = Todo, version = 1, updatedAt = now}

changeStatus :: Revision -> TaskStatus -> Word32 -> Int64 -> Transition
changeStatus current next expected now
    | current.version /= expected = Conflict
    | current.status == next = Unchanged
    | current.version == maxBound = VersionExhausted
    | otherwise =
        Changed
            Revision
                { status = next
                , version = current.version + 1
                , -- 시스템 시계가 뒤로 가더라도 수정 시각은 되돌아가지 않습니다.
                  updatedAt = max now current.updatedAt
                }

statusName :: TaskStatus -> Text
statusName = \case
    Todo -> "todo"
    Doing -> "doing"
    Done -> "done"

statusFromName :: Text -> Maybe TaskStatus
statusFromName name = find ((== name) . statusName) [minBound ..]
