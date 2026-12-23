module Interface.TaskCodec exposing
    ( changeRequest
    , createRequest
    , deleteRequest
    , emptyRequest
    , eventFromResponse
    , identityFromResponse
    , service
    )

{-| proto/taskboard/v1/task.proto의 메시지 중 화면이 쓰는 것만 옮깁니다. 필드 번호는 .proto와
같아야 하며, 어긋나면 tests/Golden.elm을 함께 보는 두 언어의 테스트가 실패합니다.
-}

import Application.Board exposing (Identity)
import Bytes exposing (Bytes)
import Domain.Task exposing (Status(..), Task, TaskEvent(..))
import Protobuf.Decode as Decode
import Protobuf.Encode as Encode


service : String
service =
    "taskboard.v1.TaskService"


emptyRequest : Bytes
emptyRequest =
    Encode.encode (Encode.message [])


createRequest : String -> Bytes
createRequest title =
    Encode.encode (Encode.message [ ( 1, Encode.string title ) ])


changeRequest : { id : String, version : Int, status : Status } -> Bytes
changeRequest { id, version, status } =
    Encode.encode
        (Encode.message
            [ ( 1, Encode.string id )
            , ( 2, Encode.int32 (statusNumber status) )
            , ( 3, Encode.uint32 version )
            ]
        )


deleteRequest : String -> Bytes
deleteRequest id =
    Encode.encode (Encode.message [ ( 1, Encode.string id ) ])


{-| Nothing은 깨진 메시지, Just Nothing은 이 화면이 모르는 새 이벤트 종류입니다.
-}
eventFromResponse : Bytes -> Maybe (Maybe TaskEvent)
eventFromResponse =
    let
        event number decoder toEvent =
            Decode.optional number decoder (\value _ -> Just (toEvent value))
    in
    Decode.decode
        (Decode.message Nothing
            [ event 1 snapshotDecoder Snapshot
            , event 2 taskDecoder Saved
            , event 3 taskDecoder Saved
            , event 4 Decode.string Deleted
            ]
        )


identityFromResponse : Bytes -> Maybe Identity
identityFromResponse =
    Decode.decode
        (Decode.message { commonName = "", transport = "", hasSession = False }
            [ Decode.optional 1 Decode.string (\value identity -> { identity | commonName = value })
            , Decode.optional 2 Decode.string (\value identity -> { identity | transport = value })
            , Decode.optional 3 Decode.bool (\value identity -> { identity | hasSession = value })
            ]
        )


snapshotDecoder : Decode.Decoder (List Task)
snapshotDecoder =
    Decode.message [] [ Decode.repeated 1 taskDecoder identity (\tasks _ -> tasks) ]


taskDecoder : Decode.Decoder Task
taskDecoder =
    Decode.message { id = "", title = "", status = Todo, createdBy = "", createdAt = 0, version = 0 }
        [ Decode.optional 1 Decode.string (\value task -> { task | id = value })
        , Decode.optional 2 Decode.string (\value task -> { task | title = value })
        , Decode.optional 3 Decode.int32 (\value task -> { task | status = statusFromNumber value })
        , Decode.optional 4 Decode.string (\value task -> { task | createdBy = value })
        , Decode.optional 5 secondsDecoder (\value task -> { task | createdAt = value })
        , Decode.optional 7 Decode.uint32 (\value task -> { task | version = value })
        ]


{-| google.protobuf.Timestamp의 초만 읽습니다. 형식은 int64지만 Elm의 정수로 정확히 다룰 수 있는
uint32로 읽습니다. 0 이상 2^32 미만(2106년까지)이면 두 형식의 바이트가 같습니다.
-}
secondsDecoder : Decode.Decoder Int
secondsDecoder =
    Decode.message 0 [ Decode.optional 1 Decode.uint32 always ]


statusNumber : Status -> Int
statusNumber status =
    case status of
        Todo ->
            1

        Doing ->
            2

        Done ->
            3


statusFromNumber : Int -> Status
statusFromNumber number =
    case number of
        2 ->
            Doing

        3 ->
            Done

        _ ->
            Todo
