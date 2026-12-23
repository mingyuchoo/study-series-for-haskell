module PureSpec (spec) where

import Data.ByteString qualified as B
import Data.Either (isLeft, isRight)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text qualified as T
import Data.Word (Word32)
import Lens.Family2 ((^.))
import Network.Socket (PortNumber)
import Proto.Google.Protobuf.Timestamp_Fields qualified as Google
import Proto.Taskboard.V1.Task qualified as Pb
import Taskboard.Domain
import Taskboard.Interface.Convert
import Taskboard.Interface.Grpc qualified as Grpc
import Taskboard.Interface.Routing
import Taskboard.Interface.SessionCookie qualified as SessionCookie
import Taskboard.Kernel (Revision (..), Transition (..), statusFromName, statusName)
import Taskboard.Kernel qualified as Kernel
import Taskboard.Server.Config (Address (..), Config (..), parseConfig)
import Test.Hspec
import Test.QuickCheck hiding (classify, sample)

-- | 버전은 경계 근처와 서로 같은 값이 자주 나오도록 고릅니다.
versions :: Gen Word32
versions = oneof [elements [0, 1, 2, maxBound - 1, maxBound], arbitraryBoundedIntegral]

statuses :: Gen TaskStatus
statuses = elements [minBound ..]

transitions :: (Revision -> TaskStatus -> Word32 -> Int64 -> Transition -> Property) -> Property
transitions check =
    forAll (Revision <$> statuses <*> versions <*> arbitraryBoundedIntegral) $ \current ->
        forAll statuses $ \status ->
            forAll (oneof [pure current.version, versions]) $ \expected ->
                forAll arbitraryBoundedIntegral $ \now ->
                    check current status expected now (Kernel.changeStatus current status expected now)

sample :: Task
sample = either (error . show) id $ do
    taskId <- parseTaskId "t-1"
    title <- parseTitle "  QUIC 공부  "
    pure (fst (create NewTask{id = taskId, title, createdBy = "alice", now = Timestamp 1_000}))

spec :: Spec
spec = do
    describe "커널 (Verus 명세를 옮긴 속성)" $ do
        it "버전이 다르면 항상, 그리고 그때만 충돌이다" . withNumTests 2_000 . transitions $
            \current _ expected _ result -> (result == Conflict) === (current.version /= expected)
        it "이미 원하는 상태면 바꾸지 않는다" . withNumTests 2_000 . transitions $
            \current status expected _ result ->
                (result == Unchanged) === (current.version == expected && current.status == status)
        it "최댓값에서는 버전을 늘리지 않는다" . withNumTests 2_000 . transitions $
            \current status expected _ result ->
                (result == VersionExhausted)
                    === (current.version == expected && current.status /= status && expected == maxBound)
        it "바뀌면 버전은 정확히 1 늘고 수정 시각은 뒤로 가지 않는다" . withNumTests 2_000 . transitions $
            \current status _ now result -> case result of
                Changed next ->
                    (next.status, toInteger next.version, next.updatedAt)
                        === (status, toInteger current.version + 1, max now current.updatedAt)
                _ -> property True
        it "상태 이름을 되돌릴 수 있다" $ do
            for_ [minBound ..] $ \status -> statusFromName (statusName status) `shouldBe` Just status
            statusFromName "DONE" `shouldBe` Nothing

    describe "도메인" $ do
        it "새 작업은 할 일, 버전 1이다" $
            (titleText sample.title, sample.status, sample.version) `shouldBe` ("QUIC 공부", Todo, 1)
        it "상태를 바꾸면 버전이 오르고 이벤트가 생긴다" $
            case changeStatus sample Done 1 (Timestamp 2_000) of
                Right (next, event) -> do
                    (next.status, next.version, next.updatedAt) `shouldBe` (Done, 2, Timestamp 2_000)
                    event `shouldBe` Just (Updated next)
                Left problem -> expectationFailure (show problem)
        it "옛 버전은 거절한다" $
            changeStatus sample Done 7 (Timestamp 2_000) `shouldBe` Left VersionConflict{expected = 7, actual = 1}
        it "제목 길이는 바이트가 아니라 글자로 센다" $ do
            parseTitle (T.replicate 100 "가") `shouldSatisfy` isRight
            parseTitle (T.replicate 101 "가") `shouldBe` Left TitleTooLong{limit = 100, actualLength = 101}
            parseTitle " \n " `shouldBe` Left EmptyTitle
            parseTitle "a\0b" `shouldBe` Left ControlCharacterInTitle
        it "ID에는 정해진 글자만 쓴다" $
            for_ ["../etc", "", "가", T.replicate 65 "a"] $
                \raw -> parseTaskId raw `shouldBe` Left InvalidId

    describe "세션" $ do
        it "만료 시각에 정확히 끝난다" $ do
            let session = openSession "alice" (Timestamp 1_000)
            isActive session (Timestamp 900_999) `shouldBe` True
            isActive session (Timestamp 901_000) `shouldBe` False
        it "토큰은 되읽을 수 있고 스스로를 드러내지 않는다" $ do
            let token = tokenFromRandom (B.replicate 32 0xAB)
            parseToken (revealToken token) `shouldBe` Right token
            sessionIdText (sessionId token) `shouldNotBe` revealToken token
            show token `shouldNotContain` "abab"
        it "잘못된 토큰은 거절한다" $
            for_ ["", "abc", T.replicate 64 "A", T.replicate 64 "g", T.replicate 65 "a"] $ \raw ->
                parseToken raw `shouldSatisfy` isLeft
        it "나뉜 쿠키 헤더에서 세션을 찾는다" $ do
            let token = tokenFromRandom (B.replicate 32 7)
                cookie = SessionCookie.toSetCookie token
            SessionCookie.fromHeaders ["a=b", "theme=dark; " <> B.takeWhile (/= 0x3B) cookie] `shouldBe` Just token
            SessionCookie.fromHeaders ["a=b", "session=x", "__Host-session=bad"] `shouldBe` Nothing
            for_ ["Path=/", "Max-Age=900", "Secure", "HttpOnly", "SameSite=Strict"] $ \attribute ->
                attribute `B.isInfixOf` cookie `shouldBe` True

    describe "라우팅" $ do
        it "Content-Type으로 요청을 나눈다" $ do
            classify (Just "application/grpc-web+proto") `shouldBe` GrpcWeb
            classify (Just "Application/gRPC-Web-Text") `shouldBe` GrpcWebText
            classify (Just "application/grpc") `shouldBe` Grpc
            classify (Just "application/grpc+proto; x=1") `shouldBe` Grpc
            classify (Just "text/plain") `shouldBe` Asset
            classify Nothing `shouldBe` Asset
        it "경로를 자산으로 바꾼다" $
            map assetKey ["/", "/tasks/42", "/assets/app.js", "/app.js?v=1.2"]
                `shouldBe` ["index.html", "index.html", "assets/app.js", "app.js"]
        it "ETag는 목록과 약한 표시, *까지 비교한다" $
            map (matchesEtag "\"a\"") ["\"a\"", "\"b\", W/\"a\"", "*", "\"b\"", "a", ""]
                `shouldBe` [True, True, True, False, False, False]
        it "HTTP/3 포트를 알린다" $ altSvc 8443 `shouldBe` "h3=\":8443\"; ma=3600"

    describe "gRPC 표현" $ do
        it "프레임은 어디서 끊겨도 되살아난다" . property $ \chunks cut ->
            let messages = map B.pack chunks
                stream = B.concat (map Grpc.frame messages)
                (frames, rest) = Grpc.unframe (B.take cut stream)
                (more, left) = Grpc.unframe (rest <> B.drop cut stream)
             in (map (.body) (frames <> more), left) === (messages, "")
        it "프레임을 풀기 전에 필요한 크기를 안다" $
            map Grpc.frameSize ["", "\0\0\0\1", "\0\0\0\1\2", Grpc.frame "abc" <> "\0"] `shouldBe` [5, 5, 263, 8]
        it "상태 메시지는 한글도 그대로 되돌아온다" $ do
            let status = Grpc.Status Grpc.Aborted "50% 먼저 수정되었습니다\n"
            Grpc.statusFromHeaders (Grpc.statusHeaders status) `shouldBe` Just status
            Grpc.statusHeaders (Grpc.Status Grpc.Aborted "가%") `shouldBe` [("grpc-status", "10"), ("grpc-message", "%EA%B0%80%25")]
        it "따로 인코딩한 base64 조각을 이어 읽는다" $ do
            Grpc.decodeBase64Chunks (Grpc.encodeBase64 "a" <> Grpc.encodeBase64 "bcd") `shouldBe` Just "abcd"
            Grpc.decodeBase64Chunks "!!!!" `shouldBe` Nothing
        it "압축되거나 깨진 요청을 거절한다" $ do
            Grpc.singleMessage "\1\0\0\0\0" `shouldSatisfy` isLeft
            Grpc.singleMessage "\0\0\0" `shouldSatisfy` isLeft
            Grpc.singleMessage (Grpc.frame "x") `shouldBe` Right "x"
        it "제한 시간을 읽는다" $
            map Grpc.parseTimeout ["10S", "5m", "1x", "", "-1S"] `shouldBe` [Just 10_000_000, Just 5_000, Nothing, Nothing, Nothing]

    describe "Protobuf 변환" $ do
        it "모르는 상태를 거절한다" $ do
            for_ [minBound ..] $ \status -> statusFromProto (statusToProto status) `shouldBe` Right status
            statusFromProto Pb.TASK_STATUS_UNSPECIFIED `shouldBe` Left UnknownStatus
            statusFromProto (toEnum 99) `shouldBe` Left UnknownStatus
        it "nanos는 음수가 되지 않는다" $ do
            let timestamp = timestampToProto (Timestamp (-1))
            (timestamp ^. Google.seconds, timestamp ^. Google.nanos) `shouldBe` (-1, 999_000_000)

    describe "설정" $ do
        it "기본값과 덮어쓰기" $ do
            let parsed = parseConfig (`lookup` [("GRPC_ADDR", "127.0.0.1:9000"), ("MTLS_ADDR", "[::1]:9001")])
            fmap (\c -> (c.httpsAddress.port, c.grpcAddress.port, c.mtlsAddress.port, c.advertiseHttp3)) parsed
                `shouldBe` Right (8443 :: PortNumber, 9000, 9001, True)
        it "잘못된 변수를 짚어 준다" $
            either id show (parseConfig (`lookup` [("HTTPS_ADDR", "8443")])) `shouldContain` "HTTPS_ADDR=8443"
