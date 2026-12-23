module CodecTest exposing (suite)

import Application.Board exposing (Message(..))
import Bytes exposing (Bytes)
import Bytes.Encode as Encode
import Dict
import Domain.Task exposing (Status(..), Task, TaskEvent(..))
import Expect
import Fuzz
import Golden
import Interface.GrpcWeb as GrpcWeb exposing (Code(..))
import Interface.TaskCodec as TaskCodec
import Interface.WatchStream as WatchStream
import Test exposing (Test, describe, fuzz2, test)


fromHex : String -> Bytes
fromHex hex =
    let
        digit char =
            String.indexes (String.fromChar char) "0123456789abcdef" |> List.head |> Maybe.withDefault 0

        pairs chars =
            case chars of
                high :: low :: rest ->
                    (digit high * 16 + digit low) :: pairs rest

                _ ->
                    []
    in
    GrpcWeb.fromList (pairs (String.toList hex))


created : Task
created =
    { id = "t-1", title = "QUIC 공부", status = Todo, createdBy = "alice", createdAt = 1800000000, version = 1 }


updated : Task
updated =
    { created | status = Done, version = 2 }


text : String -> Bytes
text =
    Encode.string >> Encode.encode


{-| 서버가 스트림 끝에 보내는 트레일러 프레임.
-}
trailer : String -> List Int
trailer content =
    128 :: List.drop 1 (GrpcWeb.toList (GrpcWeb.frame (text content)))


event : String -> List Int
event =
    fromHex >> GrpcWeb.frame >> GrpcWeb.toList


{-| 조각들을 차례로 넣었을 때 나오는 메시지 전부.
-}
receiveAll : List (List Int) -> List Message
receiveAll chunks =
    List.foldl
        (\bytes ( stream, messages ) ->
            Tuple.mapSecond ((++) messages) (WatchStream.receive { id = 1, bytes = bytes } stream)
        )
        ( WatchStream.start 1, [] )
        chunks
        |> Tuple.second


suite : Test
suite =
    describe "gRPC-Web과 protobuf"
        [ test "요청을 표준 구현과 같은 바이트로 쓴다" <|
            \_ ->
                [ TaskCodec.createRequest "QUIC 공부"
                , TaskCodec.changeRequest { id = "t-1", version = 300, status = Done }
                , TaskCodec.deleteRequest "t-1"
                , TaskCodec.emptyRequest
                ]
                    |> List.map GrpcWeb.toList
                    |> Expect.equal (List.map (fromHex >> GrpcWeb.toList) [ Golden.createRequest, Golden.changeRequest, Golden.deleteRequest, "" ])
        , test "표준 구현이 쓴 이벤트를 읽는다" <|
            \_ ->
                [ Golden.snapshot, Golden.created, Golden.updated, Golden.deleted, "", "ff" ]
                    |> List.map (fromHex >> TaskCodec.eventFromResponse)
                    |> Expect.equal
                        [ Just (Just (Snapshot [ created, updated ]))
                        , Just (Just (Saved created))
                        , Just (Just (Saved updated))
                        , Just (Just (Deleted "t-1"))
                        , Just Nothing
                        , Nothing
                        ]
        , test "신원을 읽는다" <|
            \_ ->
                TaskCodec.identityFromResponse (fromHex Golden.whoAmIResponse)
                    |> Expect.equal (Just { commonName = "alice", transport = "gRPC-Web / HTTP/3 / QUIC / UDP", hasSession = True })
        , describe "Watch 스트림"
            [ fuzz2 (Fuzz.intRange 0 400) (Fuzz.intRange 0 400) "어디서 끊겨 도착해도 같은 이벤트가 된다" <|
                \first second ->
                    let
                        bytes =
                            event Golden.snapshot ++ event Golden.deleted ++ trailer "grpc-status: 16\u{000D}\n"

                        ( low, high ) =
                            ( min first second, max first second )
                    in
                    receiveAll [ List.take low bytes, List.drop low (List.take high bytes), List.drop high bytes ]
                        |> Expect.equal
                            [ TaskEventReceived (Snapshot [ created, updated ])
                            , TaskEventReceived (Deleted "t-1")
                            , WatchEnded { unauthenticated = True }
                            ]
            , test "끝은 한 번만 알리고, 지난 스트림의 소식은 버린다" <|
                \_ ->
                    let
                        ( stream, _ ) =
                            WatchStream.receive { id = 1, bytes = trailer "grpc-status:0\u{000D}\n" } (WatchStream.start 1)
                    in
                    [ Tuple.second (WatchStream.closed { id = 1, status = Nothing } stream)
                    , Tuple.second (WatchStream.receive { id = 1, bytes = event Golden.created } (WatchStream.start 2))
                    , Tuple.second (WatchStream.closed { id = 1, status = Just 16 } (WatchStream.start 2))
                    , Tuple.second (WatchStream.closed { id = 2, status = Just 16 } (WatchStream.start 2))
                    ]
                        |> Expect.equal [ [], [], [], [ WatchEnded { unauthenticated = True } ] ]
            , test "깨진 메시지를 받으면 다시 연결한다" <|
                \_ -> receiveAll [ event "ff" ] |> Expect.equal [ WatchEnded { unauthenticated = False } ]
            ]
        , describe "단일 응답"
            [ test "성공은 메시지 하나와 상태 0이다" <|
                \_ ->
                    [ GrpcWeb.unaryResult Dict.empty (GrpcWeb.fromList (event Golden.deleted ++ trailer "grpc-status: 0\u{000D}\n"))
                    , GrpcWeb.unaryResult Dict.empty (GrpcWeb.fromList (trailer "grpc-status: 0\u{000D}\n"))
                    , GrpcWeb.unaryResult Dict.empty (text "")
                    ]
                        |> List.map (Result.map GrpcWeb.toList >> Result.mapError .code)
                        |> Expect.equal [ Ok (GrpcWeb.toList (fromHex Golden.deleted)), Err (Other 13), Err Unavailable ]
            , test "상태는 트레일러에서도 헤더에서도 읽고, 한글 메시지를 되살린다" <|
                \_ ->
                    [ GrpcWeb.unaryResult Dict.empty (GrpcWeb.fromList (trailer "grpc-status: 10\u{000D}\ngrpc-message: %EA%B0%80%25\u{000D}\n"))
                    , GrpcWeb.unaryResult (Dict.fromList [ ( "grpc-status", "10" ), ( "grpc-message", "%EA%B0%80%25" ) ]) (text "")
                    ]
                        |> List.map (Result.mapError GrpcWeb.describeFailure >> Result.map (always ()))
                        |> Expect.equal [ Err "가%", Err "가%" ]
            ]
        ]
