-- | gRPC 서비스 구현. 전송 방식과 무관하게 이 하나의 구현이 모든 요청을 처리합니다.
module Taskboard.Server.Service (Service (..), Outcome (..), call, signedOut) where

import Control.Concurrent.STM
import Data.ByteString (ByteString)
import Data.Maybe (isJust)
import Data.ProtoLens (Message, decodeMessage, defMessage, encodeMessage)
import Data.Text qualified as T
import Lens.Family2 ((&), (.~), (^.))
import Proto.Taskboard.V1.Task qualified as Pb
import Proto.Taskboard.V1.Task_Fields qualified as F
import Taskboard.Application.Ports (MissedEvents)
import Taskboard.Application.Sessions (Sessions, findActive)
import Taskboard.Application.Sessions qualified as Sessions
import Taskboard.Application.Tasks (AppError (Domain), Tasks)
import Taskboard.Application.Tasks qualified as Tasks
import Taskboard.Domain (DomainError (..), TaskEvent, errorMessage)
import Taskboard.Interface.Convert qualified as Convert
import Taskboard.Interface.Grpc (Code (Aborted, Cancelled, DataLoss, FailedPrecondition, Internal, InvalidArgument, Unauthenticated, Unimplemented), Status (..))
import Taskboard.Interface.Grpc qualified as Grpc
import Taskboard.Interface.Identity (Caller (..), transportLabel)

data Service = Service
    { tasks :: Tasks
    , sessions :: Sessions
    , sessionCheckMicros :: Int
    -- ^ 열려 있는 Watch가 세션의 만료와 로그아웃을 알아차리는 간격.
    }

data Outcome
    = Failure Status
    | Single ByteString
    | {-| 메시지들을 한 번에 보내는 함수와, 상대가 떠나면 성공하는 'STM'을 받아 마지막 상태를
      돌려줍니다.
      -}
      Stream (([ByteString] -> IO ()) -> STM () -> IO Status)

-- | @/taskboard.v1.TaskService/메서드@ 경로와 메시지 하나로 호출합니다.
call :: Service -> Maybe Caller -> ByteString -> ByteString -> IO Outcome
call service maybeCaller path input = case lookup path methods of
    Nothing -> pure (Failure (Status Unimplemented "알 수 없는 메서드입니다"))
    Just method -> maybe (pure (Failure signedOut)) method maybeCaller
  where
    methods =
        [ ("/taskboard.v1.TaskService/" <> name, method)
        | (name, method) <-
            [ ("CreateTask", decoded . createTask)
            , ("ListTasks", decoded . const listTasks)
            , ("ChangeTaskStatus", decoded . const changeTaskStatus)
            , ("DeleteTask", decoded . const deleteTask)
            , ("WatchTasks", decoded . watchTasks)
            , ("WhoAmI", decoded . whoAmI)
            , ("SignOut", decoded . signOut)
            ]
        ]

    decoded :: (Message request) => (request -> IO Outcome) -> IO Outcome
    decoded run = case decodeMessage input of
        Left reason -> pure (Failure (Status Internal ("Protobuf 메시지를 읽을 수 없습니다: " <> T.pack reason)))
        Right request -> run request

    createTask caller (request :: Pb.CreateTaskRequest) = do
        result <- Tasks.create service.tasks (request ^. F.title) caller.commonName
        pure $ respond result $ \task ->
            (defMessage :: Pb.CreateTaskResponse) & F.task .~ Convert.taskToProto task

    listTasks (_ :: Pb.ListTasksRequest) = do
        tasks <- Tasks.list service.tasks
        pure (single ((defMessage :: Pb.ListTasksResponse) & F.tasks .~ map Convert.taskToProto tasks))

    changeTaskStatus (request :: Pb.ChangeTaskStatusRequest) = case Convert.statusFromProto (request ^. F.status) of
        Left problem -> pure (Failure (toStatus (Domain problem)))
        Right status -> do
            result <- Tasks.changeStatus service.tasks (request ^. F.id) status (request ^. F.expectedVersion)
            pure $ respond result $ \task ->
                (defMessage :: Pb.ChangeTaskStatusResponse) & F.task .~ Convert.taskToProto task

    deleteTask (request :: Pb.DeleteTaskRequest) = do
        result <- Tasks.delete service.tasks (request ^. F.id)
        pure (respond result (const (defMessage :: Pb.DeleteTaskResponse)))

    watchTasks caller (_ :: Pb.WatchTasksRequest) = pure (Stream (watchStream service caller))

    whoAmI caller (_ :: Pb.WhoAmIRequest) =
        pure . single $
            (defMessage :: Pb.WhoAmIResponse)
                & F.commonName .~ caller.commonName
                & F.transport .~ transportLabel caller.transport
                & F.hasSession .~ isJust caller.session

    signOut caller (_ :: Pb.SignOutRequest) = do
        Sessions.signOut service.sessions caller.commonName
        pure (single (defMessage :: Pb.SignOutResponse))

single :: (Message response) => response -> Outcome
single = Single . encodeMessage

respond :: (Message response) => Either AppError a -> (a -> response) -> Outcome
respond result toMessage = either (Failure . toStatus) (single . toMessage) result

signedOut :: Status
signedOut = Status Unauthenticated "로그인이 필요합니다"

toStatus :: AppError -> Status
toStatus = \case
    Tasks.NotFound -> Status Grpc.NotFound "작업을 찾을 수 없습니다"
    Domain problem -> Status (codeOf problem) (errorMessage problem)
  where
    codeOf = \case
        VersionConflict{} -> Aborted
        VersionExhaustedError -> FailedPrecondition
        _ -> InvalidArgument

data Wake = Events (Either MissedEvents [TaskEvent]) | CheckSession | Gone

{-| 스냅샷을 먼저 보내고 변경 사항을 이어 보냅니다. 보내는 동안 밀린 변경은 한 번에 보내므로,
변경이 몰려도 이벤트마다 암호화와 시스템 콜을 되풀이하지 않습니다.
-}
watchStream :: Service -> Caller -> ([ByteString] -> IO ()) -> STM () -> IO Status
watchStream service caller send gone =
    Tasks.watch service.tasks $ \snapshot next -> do
        send [encodeMessage (Convert.snapshotToProto snapshot)]
        let loop timer = do
                wake <-
                    atomically $
                        (Gone <$ gone)
                            `orElse` (CheckSession <$ timer)
                            `orElse` (Events <$> next)
                case wake of
                    Gone -> pure (Status Cancelled "")
                    Events (Left _) -> pure (Status DataLoss "이벤트를 놓쳤습니다")
                    Events (Right events) -> send (map (encodeMessage . Convert.eventToProto) events) >> loop timer
                    CheckSession -> do
                        active <- sessionActive
                        if active then newTimer >>= loop else pure signedOut
        newTimer >>= loop
  where
    -- 인증서로 연결했다면 확인할 세션이 없습니다.
    newTimer = case caller.session of
        Nothing -> pure retry
        Just _ -> do
            due <- registerDelay service.sessionCheckMicros
            pure (readTVar due >>= check)
    sessionActive = maybe (pure True) (fmap isJust . findActive service.sessions) caller.session
