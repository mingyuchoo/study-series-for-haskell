-- | Protobuf 메시지 ↔ 도메인 값.
module Taskboard.Interface.Convert (
    statusFromProto,
    statusToProto,
    timestampToProto,
    taskToProto,
    snapshotToProto,
    eventToProto,
) where

import Data.ProtoLens (defMessage)
import Lens.Family2 ((&), (.~))
import Proto.Google.Protobuf.Timestamp qualified as Google
import Proto.Google.Protobuf.Timestamp_Fields qualified as Google
import Proto.Taskboard.V1.Task qualified as Pb
import Proto.Taskboard.V1.Task_Fields qualified as F
import Taskboard.Domain

statusFromProto :: Pb.TaskStatus -> Either DomainError TaskStatus
statusFromProto = \case
    Pb.TASK_STATUS_TODO -> Right Todo
    Pb.TASK_STATUS_DOING -> Right Doing
    Pb.TASK_STATUS_DONE -> Right Done
    _ -> Left UnknownStatus

statusToProto :: TaskStatus -> Pb.TaskStatus
statusToProto = \case
    Todo -> Pb.TASK_STATUS_TODO
    Doing -> Pb.TASK_STATUS_DOING
    Done -> Pb.TASK_STATUS_DONE

timestampToProto :: Timestamp -> Google.Timestamp
timestampToProto (Timestamp millis) =
    defMessage
        & Google.seconds .~ seconds
        & Google.nanos .~ fromIntegral rest * 1_000_000
  where
    -- divMod은 내림이므로 1970년 이전에도 nanos가 음수가 되지 않습니다.
    (seconds, rest) = millis `divMod` 1_000

taskToProto :: Task -> Pb.Task
taskToProto task =
    defMessage
        & F.id .~ taskIdText task.id
        & F.title .~ titleText task.title
        & F.status .~ statusToProto task.status
        & F.createdBy .~ task.createdBy
        & F.createdAt .~ timestampToProto task.createdAt
        & F.updatedAt .~ timestampToProto task.updatedAt
        & F.version .~ task.version

snapshotToProto :: [Task] -> Pb.WatchTasksResponse
snapshotToProto tasks = defMessage & F.snapshot .~ (defMessage & F.tasks .~ map taskToProto tasks)

eventToProto :: TaskEvent -> Pb.WatchTasksResponse
eventToProto = \case
    Created task -> defMessage & F.created .~ taskToProto task
    Updated task -> defMessage & F.updated .~ taskToProto task
    Deleted taskId -> defMessage & F.deletedId .~ taskIdText taskId
