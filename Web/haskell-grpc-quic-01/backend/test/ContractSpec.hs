{-| Elm은 .proto에서 코드를 생성하지 않고 작은 코덱을 직접 갖고 있습니다. 두 언어가 같은
바이트를 쓰는지, 생성된 Haskell 코드가 만든 값을 Elm 테스트(@Golden.elm@)와 맞춰 봅니다.
-}
module ContractSpec (spec) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.Foldable (for_)
import Data.ProtoLens (defMessage, encodeMessage)
import Data.Text qualified as T
import Data.Text.IO.Utf8 qualified as T
import Lens.Family2 ((&), (.~))
import Proto.Taskboard.V1.Task qualified as Pb
import Proto.Taskboard.V1.Task_Fields qualified as F
import Taskboard.Domain
import Taskboard.Interface.Convert
import Test.Hspec
import Text.Printf (printf)

golden :: [(String, ByteString)]
golden =
    [ ("snapshot", encodeMessage (snapshotToProto [task, changed]))
    , ("created", encodeMessage (eventToProto (Created task)))
    , ("updated", encodeMessage (eventToProto (Updated changed)))
    , ("deleted", encodeMessage (eventToProto (Deleted task.id)))
    , ("createRequest", encodeMessage ((defMessage :: Pb.CreateTaskRequest) & F.title .~ "QUIC 공부"))
    ,
        ( "changeRequest"
        , encodeMessage $
            (defMessage :: Pb.ChangeTaskStatusRequest)
                & F.id .~ "t-1"
                & F.status .~ Pb.TASK_STATUS_DONE
                & F.expectedVersion .~ 300
        )
    , ("deleteRequest", encodeMessage ((defMessage :: Pb.DeleteTaskRequest) & F.id .~ "t-1"))
    ,
        ( "whoAmIResponse"
        , encodeMessage $
            (defMessage :: Pb.WhoAmIResponse)
                & F.commonName .~ "alice"
                & F.transport .~ "gRPC-Web / HTTP/3 / QUIC / UDP"
                & F.hasSession .~ True
        )
    ]
  where
    task = either (error . show) id $ do
        key <- parseTaskId "t-1"
        title <- parseTitle "QUIC 공부"
        pure (fst (create NewTask{id = key, title, createdBy = "alice", now = Timestamp 1_800_000_000_123}))
    changed = either (error . show) fst (changeStatus task Done 1 (Timestamp 1_800_000_001_000))

spec :: Spec
spec = it "frontend/tests/Golden.elm의 바이트와 일치한다" $ do
    source <- T.readFile "../frontend/tests/Golden.elm"
    for_ golden $ \(name, bytes) ->
        (name, T.pack ("\"" <> hex bytes <> "\"") `T.isInfixOf` source) `shouldBe` (name, True)
  where
    hex = concatMap (printf "%02x") . B.unpack
