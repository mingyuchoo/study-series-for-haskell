{-| 실제 TCP와 UDP 소켓을 열고 모든 전송 방식을 mTLS로 검증합니다. 인증서는 openssl로
테스트마다 새로 만듭니다.
-}
module TransportSpec (spec) where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.STM
import Control.Exception (SomeException, finally, try)
import Control.Monad (void)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.Either (isLeft)
import Data.Foldable (for_)
import Data.IP (IP)
import Data.Maybe (fromJust, fromMaybe)
import Data.ProtoLens (Message, decodeMessageOrDie, defMessage, encodeMessage)
import Data.Text qualified as T
import Lens.Family2 ((&), (.~), (^.))
import Network.HTTP.Types (Header)
import Proto.Taskboard.V1.Task qualified as Pb
import Proto.Taskboard.V1.Task_Fields qualified as F
import System.Directory (createDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process.Typed
import System.Timeout (timeout)
import Taskboard.Client
import Taskboard.Interface.Grpc qualified as Grpc
import Taskboard.Server
import Taskboard.Server.Config (Address (..), Config (..))
import Taskboard.Server.Log qualified as Log
import Test.Hspec

data World = World {directory :: FilePath, server :: RunningServer}

openssl :: [String] -> IO ()
openssl arguments = void (readProcess_ (proc "openssl" arguments))

-- | @폴더/이름.crt@, @폴더/이름.key@를 만듭니다. 이름이 곧 CN입니다.
authority, issueServer, issueClient :: FilePath -> String -> IO ()
authority directory name =
    openssl
        [ "req"
        , "-x509"
        , "-newkey"
        , "ec"
        , "-pkeyopt"
        , "ec_paramgen_curve:P-256"
        , "-nodes"
        , "-days"
        , "2"
        , "-keyout"
        , directory </> name <> ".key"
        , "-out"
        , directory </> name <> ".crt"
        , "-subj"
        , "/CN=test " <> name
        , "-addext"
        , "basicConstraints=critical,CA:TRUE"
        , "-addext"
        , "keyUsage=critical,keyCertSign"
        ]
issueServer directory name = issue directory "ca" name name "serverAuth"
issueClient directory name = issue directory "ca" name name "clientAuth"

issue :: FilePath -> String -> String -> String -> String -> IO ()
issue directory ca name cn usage =
    openssl
        [ "req"
        , "-x509"
        , "-newkey"
        , "ec"
        , "-pkeyopt"
        , "ec_paramgen_curve:P-256"
        , "-nodes"
        , "-days"
        , "2"
        , "-CA"
        , directory </> ca <> ".crt"
        , "-CAkey"
        , directory </> ca <> ".key"
        , "-keyout"
        , directory </> name <> ".key"
        , "-out"
        , directory </> name <> ".crt"
        , "-subj"
        , "/CN=" <> cn
        , "-addext"
        , "basicConstraints=critical,CA:FALSE"
        , "-addext"
        , "extendedKeyUsage=" <> usage
        , "-addext"
        , "subjectAltName=DNS:localhost"
        ]

withWorld :: (World -> IO a) -> IO a
withWorld body = withSystemTempDirectory "taskboard" $ \directory -> do
    authority directory "ca"
    issueServer directory "localhost"
    mapM_ (issueClient directory) ["alice", "bob", "carol"]
    createDirectory (directory </> "dist")
    B.writeFile (directory </> "dist" </> "index.html") "<h1>taskboard</h1>"
    let anyPort = Address (read "127.0.0.1" :: IP) 0
        config =
            Config
                { httpsAddress = anyPort
                , mtlsAddress = anyPort
                , grpcAddress = anyPort
                , publicHost = "localhost"
                , advertiseHttp3 = True
                , database = directory </> "db.sqlite"
                , assetsDir = directory </> "dist"
                , caCert = directory </> "ca.crt"
                , serverCert = directory </> "localhost.crt"
                , serverKey = directory </> "localhost.key"
                , logLevel = Log.Error
                }
    withServer Log.silent config $ \server -> body World{..}

data Port = Https | Mtls | Native

connect :: World -> Transport -> Port -> Maybe String -> (Channel -> IO a) -> IO a
connect world transport port name body = do
    tls <- loadClientTls world.directory name
    withChannel transport tls (portNumber world port) body

portNumber :: World -> Port -> Int
portNumber world = \case
    Https -> fromIntegral world.server.httpsPort
    Mtls -> fromIntegral world.server.mtlsPort
    Native -> fromIntegral world.server.grpcPort

url :: World -> Port -> ByteString -> ByteString
url world port path = "https://localhost:" <> BC.pack (show (portNumber world port)) <> path

whoAmI :: Channel -> IO (T.Text, T.Text, Bool)
whoAmI channel = identity <$> unary channel "WhoAmI" (defMessage :: Pb.WhoAmIRequest)

identity :: Pb.WhoAmIResponse -> (T.Text, T.Text, Bool)
identity me = (me ^. F.commonName, me ^. F.transport, me ^. F.hasSession)

-- | gRPC-Web 호출. (메시지들, 상태).
grpcWeb :: (Message request) => Channel -> [Header] -> ByteString -> request -> IO ([ByteString], Grpc.Status)
grpcWeb channel extra method message = do
    response <- http channel "POST" ("/taskboard.v1.TaskService/" <> method) (webHeaders <> extra) (Grpc.frame (encodeMessage message))
    response.status `shouldBe` 200
    let (frames, rest) = Grpc.unframe response.body
    rest `shouldBe` ""
    let trailers = concat [parseTrailers frame.body | frame <- frames, frame.flag == 0x80]
    pure ([frame.body | frame <- frames, frame.flag == 0], fromMaybe missing (Grpc.statusFromHeaders (trailers <> response.headers)))
  where
    missing = Grpc.Status Grpc.Unknown "상태가 없습니다"

webHeaders :: [Header]
webHeaders = [("content-type", "application/grpc-web+proto")]

parseTrailers :: ByteString -> [Header]
parseTrailers text =
    [ if name == "grpc-status" then ("grpc-status", BC.strip (B.drop 1 value)) else ("grpc-message", BC.strip (B.drop 1 value))
    | line <- BC.lines text
    , let (name, value) = BC.break (== ':') line
    ]

codeOf :: IO a -> IO (Maybe Grpc.Code)
codeOf action = either (\(GrpcError status) -> Just status.code) (const Nothing) <$> try action

within :: Int -> IO a -> IO a
within seconds action = timeout (seconds * 1_000_000) action >>= maybe (fail "시간 안에 끝나지 않았습니다") pure

signInCookie :: World -> IO ByteString
signInCookie world = connect world H2 Mtls (Just "alice") $ \channel -> do
    response <- http channel "GET" "/login" [] ""
    (response.status, lookup "location" response.headers) `shouldBe` (303, Just (url world Https "/"))
    lookup "alt-svc" response.headers `shouldBe` Nothing
    pure (BC.takeWhile (/= ';') (fromJust (lookup "set-cookie" response.headers)))

spec :: Spec
spec = around withWorld $ do
    it "모든 전송이 같은 서비스에 신원과 함께 닿는다" $ \world -> do
        connect world H2 Native (Just "bob") whoAmI `shouldReturn` ("bob", "gRPC / HTTP/2 / TLS / TCP", False)
        connect world H3 Https (Just "carol") whoAmI `shouldReturn` ("carol", "gRPC / HTTP/3 / QUIC / UDP", False)
        for_ [(H2, Mtls, "gRPC-Web / TLS / TCP"), (H3, Https, "gRPC-Web / HTTP/3 / QUIC / UDP")] $ \(transport, port, label) ->
            connect world transport port (Just "alice") $ \channel -> do
                (messages, status) <- grpcWeb channel [] "WhoAmI" (defMessage :: Pb.WhoAmIRequest)
                map (identity . decodeMessageOrDie) messages `shouldBe` [("alice", label, False)]
                status `shouldBe` Grpc.ok

    it "한 전송의 변경이 다른 전송의 Watch에 전달된다" $ \world -> do
        events <- newTQueueIO
        let next = within 5 (atomically (readTQueue events))
            watcher = connect world H3 Https (Just "carol") $ \channel ->
                serverStream channel "WatchTasks" (defMessage :: Pb.WatchTasksRequest) (\update -> atomically (writeTQueue events ((update :: Pb.WatchTasksResponse) ^. F.maybe'event)))
        thread <- forkIO watcher
        flip finally (killThread thread) $ do
            next `shouldReturn` Just (Pb.WatchTasksResponse'Snapshot defMessage)
            task <- connect world H2 Mtls (Just "alice") $ \channel -> do
                (messages, _) <- grpcWeb channel [] "CreateTask" ((defMessage :: Pb.CreateTaskRequest) & F.title .~ "브라우저에서")
                pure ((decodeMessageOrDie (head' messages) :: Pb.CreateTaskResponse) ^. F.task)
            task ^. F.createdBy `shouldBe` "alice"
            next `shouldReturn` Just (Pb.WatchTasksResponse'Created task)
            connect world H2 Native (Just "bob") $ \channel -> do
                let request =
                        (defMessage :: Pb.ChangeTaskStatusRequest)
                            & F.id .~ (task ^. F.id)
                            & F.status .~ Pb.TASK_STATUS_DONE
                            & F.expectedVersion .~ 1
                    change = unary channel "ChangeTaskStatus" request :: IO Pb.ChangeTaskStatusResponse
                updated <- change
                next `shouldReturn` Just (Pb.WatchTasksResponse'Updated (updated ^. F.task))
                -- 같은 버전으로 다시 바꾸면 충돌입니다.
                codeOf change `shouldReturn` Just Grpc.Aborted
                _ <- unary channel "DeleteTask" ((defMessage :: Pb.DeleteTaskRequest) & F.id .~ (task ^. F.id)) :: IO Pb.DeleteTaskResponse
                next `shouldReturn` Just (Pb.WatchTasksResponse'DeletedId (task ^. F.id))

    it "오류 코드와 메시지는 어느 전송에서나 같다" $ \world -> do
        let blank = (defMessage :: Pb.CreateTaskRequest) & F.title .~ " "
            expected = Grpc.Status Grpc.InvalidArgument "제목을 입력해 주세요"
        for_ [(H2, Native), (H3, Https)] $ \(transport, port) ->
            connect world transport port (Just "alice") $ \channel ->
                (unary channel "CreateTask" blank :: IO Pb.CreateTaskResponse) `shouldThrow` (== GrpcError expected)
        for_ [(H2, Mtls), (H3, Https)] $ \(transport, port) ->
            connect world transport port (Just "alice") $ \channel ->
                grpcWeb channel [] "CreateTask" blank `shouldReturn` ([], expected)
        connect world H2 Native (Just "alice") $ \channel ->
            codeOf (unary channel "Nope" blank :: IO Pb.CreateTaskResponse) `shouldReturn` Just Grpc.Unimplemented

    it "신뢰할 수 없거나 없는 클라이언트 인증서를 거절한다" $ \world -> do
        authority world.directory "stranger"
        issue world.directory "stranger" "forged" "alice" "clientAuth"
        -- 같은 CA가 서명했더라도 서버용 인증서로는 로그인할 수 없습니다.
        issue world.directory "ca" "misused" "alice" "serverAuth"
        for_ [(H2, Mtls), (H2, Native), (H3, Https)] $ \(transport, port) ->
            for_ ["forged", "misused"] $ \name -> do
                result <- within 10 (try (connect world transport port (Just name) whoAmI))
                (result :: Either SomeException (T.Text, T.Text, Bool)) `shouldSatisfy` isLeft
        for_ [Mtls, Native] $ \port -> do
            result <- within 10 (try (connect world H2 port Nothing whoAmI))
            (result :: Either SomeException (T.Text, T.Text, Bool)) `shouldSatisfy` isLeft
        -- 거절한 뒤에도 서버는 살아 있습니다.
        connect world H3 Https (Just "alice") whoAmI `shouldReturn` ("alice", "gRPC / HTTP/3 / QUIC / UDP", False)

    it "HTTP/2로 화면을 제공하고 HTTP/3를 광고한다" $ \world -> connect world H2 Https Nothing $ \channel -> do
        page <- http channel "GET" "/any/screen" [] ""
        (page.status, page.body) `shouldBe` (200, "<h1>taskboard</h1>")
        lookup "alt-svc" page.headers `shouldBe` Just ("h3=\":" <> BC.pack (show (portNumber world Https)) <> "\"; ma=3600")
        lookup "content-security-policy" page.headers `shouldSatisfy` maybe False (url world Mtls "" `B.isInfixOf`)
        missing <- http channel "GET" "/missing.js" [] ""
        missing.status `shouldBe` 404
        native <- http channel "POST" "/" [("content-type", "application/grpc")] ""
        native.status `shouldBe` 415
        huge <- http channel "POST" "/taskboard.v1.TaskService/CreateTask" webHeaders (B.replicate (100 * 1024) 0)
        huge.status `shouldBe` 413
        -- 바뀌지 않은 화면은 다시 보내지 않습니다.
        let etag = fromMaybe "" (lookup "etag" page.headers)
        fresh <- http channel "GET" "/" [("if-none-match", etag)] ""
        (fresh.status, fresh.body, lookup "etag" fresh.headers) `shouldBe` (304, "", Just etag)
        stale <- http channel "GET" "/" [("if-none-match", "\"old\"")] ""
        (stale.status, stale.body) `shouldBe` (200, page.body)
        headOnly <- http channel "HEAD" "/" [] ""
        (headOnly.status, headOnly.body) `shouldBe` (200, "")

    it "HTTP/3로도 화면을 제공한다" $ \world -> connect world H3 Https Nothing $ \channel -> do
        page <- http channel "GET" "/" [] ""
        (page.status, lookup "content-type" page.headers, page.body)
            `shouldBe` (200, Just "text/html; charset=utf-8", "<h1>taskboard</h1>")
        huge <- http channel "POST" "/taskboard.v1.TaskService/CreateTask" webHeaders (B.replicate (100 * 1024) 0)
        huge.status `shouldBe` 413

    it "gRPC-Web-Text(base64)도 받는다" $ \world -> connect world H3 Https (Just "alice") $ \channel -> do
        response <- http channel "POST" "/taskboard.v1.TaskService/WhoAmI" [("content-type", "application/grpc-web-text")] (Grpc.encodeBase64 (Grpc.frame ""))
        let (frames, _) = Grpc.unframe (fromMaybe "" (Grpc.decodeBase64Chunks response.body))
        map (.flag) frames `shouldBe` [0, 0x80]

    it "브라우저는 mTLS로 로그인한 뒤 HTTP/3를 쿠키로 쓴다" $ \world -> do
        -- 로그인 전에는 HTTP/2와 HTTP/3 모두 거절합니다.
        for_ [H2, H3] $ \transport -> connect world transport Https Nothing $ \channel -> do
            (_, status) <- grpcWeb channel [] "WhoAmI" (defMessage :: Pb.WhoAmIRequest)
            status.code `shouldBe` Grpc.Unauthenticated
            start <- http channel "GET" "/login" [] ""
            (start.status, lookup "location" start.headers) `shouldBe` (303, Just (url world Mtls "/login"))

        cookie <- signInCookie world
        connect world H3 Https Nothing $ \channel -> do
            let as value = [("cookie", "theme=dark"), ("cookie", value)]
                ask value = grpcWeb channel (as value) "WhoAmI" (defMessage :: Pb.WhoAmIRequest)
            (messages, _) <- ask cookie
            map (identity . decodeMessageOrDie) messages `shouldBe` [("alice", "gRPC-Web / HTTP/3 / QUIC / UDP", True)]
            (_, forged) <- ask ("__Host-session=" <> BC.replicate 64 '0')
            forged.code `shouldBe` Grpc.Unauthenticated

            -- 로그아웃하면 쿠키가 무효가 되고, 이미 열린 Watch도 끊깁니다.
            watched <- newEmptyTMVarIO
            void . forkIO $
                grpcWeb channel (as cookie) "WatchTasks" (defMessage :: Pb.WatchTasksRequest) >>= atomically . putTMVar watched
            threadDelay 300_000
            (_, out) <- grpcWeb channel (as cookie) "SignOut" (defMessage :: Pb.SignOutRequest)
            out `shouldBe` Grpc.ok
            (_, rejected) <- ask cookie
            rejected.code `shouldBe` Grpc.Unauthenticated
            (snapshot, final) <- within 5 (atomically (takeTMVar watched))
            length snapshot `shouldBe` 1
            final.code `shouldBe` Grpc.Unauthenticated
  where
    head' = \case
        first : _ -> first
        [] -> error "응답 메시지가 없습니다"
