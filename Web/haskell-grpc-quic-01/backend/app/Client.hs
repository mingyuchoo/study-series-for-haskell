{-# LANGUAGE ApplicativeDo #-}

-- | 같은 서비스를 HTTP/2 또는 HTTP/3(QUIC)로 호출해 보는 CLI.
module Main (main) where

import Control.Exception (displayException, handle)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO.Utf8 qualified as T
import Lens.Family2 ((&), (.~), (^.))
import Options.Applicative
import Proto.Taskboard.V1.Task qualified as Pb
import Proto.Taskboard.V1.Task_Fields qualified as F
import System.Environment (lookupEnv)
import System.Exit (die)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stdout)
import Taskboard.Client

data Args = Args
    { transport :: Transport
    , port :: Maybe Int
    , certDir :: FilePath
    , identity :: String
    , command :: Command
    }

data Command
    = WhoAmI
    | List
    | Add Text
    | Move Text Pb.TaskStatus
    | Delete Text
    | Watch

arguments :: FilePath -> Parser Args
arguments defaultCerts = do
    transport <- option (maybeReader readTransport) (long "transport" <> metavar "h2|h3" <> value H3 <> help "사용할 전송 방식 (기본값: h3)")
    port <- optional (option auto (long "port" <> metavar "PORT" <> help "서버 포트 (기본값: h3는 8443, h2는 50051)"))
    certDir <- strOption (long "cert-dir" <> metavar "DIR" <> value defaultCerts <> showDefault <> help "인증서 폴더 (환경 변수 CERT_DIR)")
    identity <- strOption (long "identity" <> metavar "NAME" <> value "alice" <> showDefault <> help "사용할 클라이언트 인증서 이름")
    chosen <-
        hsubparser $
            sub "whoami" "서버가 본 호출자와 전송 방식" (pure WhoAmI)
                <> sub "list" "작업 목록" (pure List)
                <> sub "add" "작업 추가" (Add <$> strArgument (metavar "TITLE"))
                <> sub "move" "상태 변경. 현재 버전은 목록에서 찾아 사용합니다" (Move <$> taskId <*> argument (maybeReader readStatus) (metavar "todo|doing|done"))
                <> sub "delete" "작업 삭제" (Delete <$> taskId)
                <> sub "watch" "변경 사항을 계속 출력" (pure Watch)
    pure Args{command = chosen, ..}
  where
    sub name text parser = command name (info parser (progDesc text))
    taskId = strArgument (metavar "ID")
    readTransport = \case "h2" -> Just H2; "h3" -> Just H3; _ -> Nothing
    readStatus = \case
        "todo" -> Just Pb.TASK_STATUS_TODO
        "doing" -> Just Pb.TASK_STATUS_DOING
        "done" -> Just Pb.TASK_STATUS_DONE
        _ -> Nothing

main :: IO ()
main = do
    hSetBuffering stdout LineBuffering
    hideTeardownNoise
    defaultCerts <- fromMaybe "../certs" <$> lookupEnv "CERT_DIR"
    args <- execParser (info (arguments defaultCerts <**> helper) (fullDesc <> header "Taskboard gRPC 클라이언트"))
    tls <- loadClientTls args.certDir (Just args.identity)
    let port = fromMaybe (if args.transport == H3 then 8443 else 50051) args.port
    handle (\problem -> die (displayException (problem :: GrpcError))) $
        withChannel args.transport tls port (run args.command)

run :: Command -> Channel -> IO ()
run chosen channel = case chosen of
    WhoAmI -> do
        me <- unary channel "WhoAmI" (defMessage :: Pb.WhoAmIRequest) :: IO Pb.WhoAmIResponse
        T.putStrLn (me ^. F.commonName <> " (" <> me ^. F.transport <> ")")
    List -> tasks >>= mapM_ (T.putStrLn . describe)
    Add title -> do
        created <- unary channel "CreateTask" ((defMessage :: Pb.CreateTaskRequest) & F.title .~ title) :: IO Pb.CreateTaskResponse
        T.putStrLn (describe (created ^. F.task))
    Move key status -> do
        current <- find ((== key) . (^. F.id)) <$> tasks
        case current of
            Nothing -> die "작업을 찾을 수 없습니다"
            Just task -> do
                let request =
                        (defMessage :: Pb.ChangeTaskStatusRequest)
                            & F.id .~ key
                            & F.status .~ status
                            & F.expectedVersion .~ (task ^. F.version)
                changed <- unary channel "ChangeTaskStatus" request :: IO Pb.ChangeTaskStatusResponse
                T.putStrLn (describe (changed ^. F.task))
    Delete key -> do
        _ <- unary channel "DeleteTask" ((defMessage :: Pb.DeleteTaskRequest) & F.id .~ key) :: IO Pb.DeleteTaskResponse
        pure ()
    Watch -> serverStream channel "WatchTasks" (defMessage :: Pb.WatchTasksRequest) (mapM_ T.putStrLn . eventLines)
  where
    tasks = (^. F.tasks) <$> (unary channel "ListTasks" (defMessage :: Pb.ListTasksRequest) :: IO Pb.ListTasksResponse)

eventLines :: Pb.WatchTasksResponse -> [Text]
eventLines message = case message ^. F.maybe'event of
    Just (Pb.WatchTasksResponse'Snapshot snapshot) -> map (("= " <>) . describe) (snapshot ^. F.tasks)
    Just (Pb.WatchTasksResponse'Created task) -> ["+ " <> describe task]
    Just (Pb.WatchTasksResponse'Updated task) -> ["~ " <> describe task]
    Just (Pb.WatchTasksResponse'DeletedId key) -> ["- " <> key]
    Nothing -> []

describe :: Pb.Task -> Text
describe task =
    T.concat
        [ task ^. F.id
        , " ["
        , T.replace "TASK_STATUS_" "" (T.pack (show (task ^. F.status)))
        , "] "
        , task ^. F.title
        , " (v"
        , T.pack (show (task ^. F.version))
        , ", "
        , task ^. F.createdBy
        , ")"
        ]
