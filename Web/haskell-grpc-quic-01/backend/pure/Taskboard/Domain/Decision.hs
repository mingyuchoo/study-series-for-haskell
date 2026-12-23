{-| 업무 규칙: "현재 상태 + 명령 → 다음 상태 + 이벤트". 저장과 발행은 바깥 계층의
몫입니다.
-}
module Taskboard.Domain.Decision (
    NewTask (..),
    create,
    changeStatus,
    delete,
) where

import Data.Text (Text)
import Data.Word (Word32)
import Taskboard.Domain.Task
import Taskboard.Kernel qualified as Kernel

data NewTask = NewTask
    { id :: !TaskId
    , title :: !TaskTitle
    , createdBy :: !Text
    , now :: !Timestamp
    }

create :: NewTask -> (Task, TaskEvent)
create new = (task, Created task)
  where
    Timestamp now = new.now
    first = Kernel.firstRevision now
    task =
        Task
            { id = new.id
            , title = new.title
            , status = first.status
            , createdBy = new.createdBy
            , createdAt = new.now
            , updatedAt = Timestamp first.updatedAt
            , version = first.version
            }

{-| 전이 규칙은 커널이 정하고, 여기서는 결과를 도메인 값으로 옮깁니다. 같은 상태로의
변경은 이벤트가 없습니다('Nothing'). 저장할 것도 알릴 것도 없다는 뜻입니다.
-}
changeStatus :: Task -> TaskStatus -> Word32 -> Timestamp -> Either DomainError (Task, Maybe TaskEvent)
changeStatus task status expected (Timestamp now) =
    case Kernel.changeStatus current status expected now of
        Kernel.Unchanged -> Right (task, Nothing)
        Kernel.Changed next ->
            let changed =
                    Task
                        { id = task.id
                        , title = task.title
                        , createdBy = task.createdBy
                        , createdAt = task.createdAt
                        , status = next.status
                        , version = next.version
                        , updatedAt = Timestamp next.updatedAt
                        }
             in Right (changed, Just (Updated changed))
        Kernel.Conflict -> Left VersionConflict{expected, actual = task.version}
        Kernel.VersionExhausted -> Left VersionExhaustedError
  where
    Timestamp updatedAt = task.updatedAt
    current = Kernel.Revision{status = task.status, version = task.version, updatedAt}

delete :: TaskId -> TaskEvent
delete = Deleted
