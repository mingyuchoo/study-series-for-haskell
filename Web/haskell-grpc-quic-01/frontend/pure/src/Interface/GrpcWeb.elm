module Interface.GrpcWeb exposing
    ( Code(..)
    , Frames
    , Status
    , codeFromInt
    , describeFailure
    , emptyStream
    , feed
    , frame
    , fromList
    , statusFromHeaders
    , toList
    , unaryResult
    )

{-| gRPC-Web의 본문 형식입니다. 메시지마다 5바이트 머리말(표시 1바이트, 길이 4바이트)이 붙고,
마지막 프레임(표시 0x80)에는 HTTP 트레일러 대신 상태가 글자로 담깁니다.
-}

import Bytes exposing (Bytes, Endianness(..))
import Bytes.Decode as Decode
import Bytes.Encode as Encode
import Dict exposing (Dict)
import Url


{-| 화면이 구분해서 다루는 상태 코드만 이름을 붙입니다.
-}
type Code
    = Ok_
    | InvalidArgument
    | DeadlineExceeded
    | NotFound
    | FailedPrecondition
    | Aborted
    | Unavailable
    | Unauthenticated
    | Other Int


type alias Status =
    { code : Code, message : String }


codeFromInt : Int -> Code
codeFromInt code =
    case code of
        0 ->
            Ok_

        3 ->
            InvalidArgument

        4 ->
            DeadlineExceeded

        5 ->
            NotFound

        9 ->
            FailedPrecondition

        10 ->
            Aborted

        14 ->
            Unavailable

        16 ->
            Unauthenticated

        other ->
            Other other


{-| 상태 코드를 사용자에게 보여 줄 문장으로 바꿉니다.
-}
describeFailure : Status -> String
describeFailure { code, message } =
    if List.member code [ InvalidArgument, Aborted, NotFound, FailedPrecondition ] then
        message

    else
        case code of
            Unauthenticated ->
                "로그인이 만료되었습니다. 다시 연결된 뒤 시도해 주세요"

            DeadlineExceeded ->
                "서버 응답이 늦어 요청을 중단했습니다. 목록에서 결과를 확인해 주세요"

            _ ->
                "서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요"


frame : Bytes -> Bytes
frame message =
    Encode.encode
        (Encode.sequence
            [ Encode.unsignedInt8 0
            , Encode.unsignedInt32 BE (Bytes.width message)
            , Encode.bytes message
            ]
        )


type alias Frames =
    { messages : List Bytes, trailer : Maybe Status, rest : Bytes }


emptyStream : Bytes
emptyStream =
    fromList []


{-| 남아 있던 바이트에 새 조각을 이어 붙이고, 완성된 프레임을 모두 꺼냅니다.
-}
feed : Bytes -> Bytes -> Frames
feed rest chunk =
    collect [] (Encode.encode (Encode.sequence [ Encode.bytes rest, Encode.bytes chunk ]))


collect : List Bytes -> Bytes -> Frames
collect messages buffer =
    case Decode.decode (decodeFrame (Bytes.width buffer)) buffer of
        Nothing ->
            { messages = List.reverse messages, trailer = Nothing, rest = buffer }

        Just ( 0, message, rest ) ->
            collect (message :: messages) rest

        Just ( _, trailer, rest ) ->
            { messages = List.reverse messages, trailer = Just (statusFromTrailer trailer), rest = rest }


decodeFrame : Int -> Decode.Decoder ( Int, Bytes, Bytes )
decodeFrame width =
    Decode.map2 Tuple.pair Decode.unsignedInt8 (Decode.unsignedInt32 BE)
        |> Decode.andThen
            (\( flag, length ) ->
                Decode.map2 (\body rest -> ( flag, body, rest ))
                    (Decode.bytes length)
                    (Decode.bytes (max 0 (width - 5 - length)))
            )


statusFromTrailer : Bytes -> Status
statusFromTrailer bytes =
    Decode.decode (Decode.string (Bytes.width bytes)) bytes
        |> Maybe.withDefault ""
        |> String.lines
        |> List.filterMap
            (\line ->
                case String.split ":" line of
                    name :: value ->
                        Just ( String.toLower (String.trim name), String.trim (String.join ":" value) )

                    [] ->
                        Nothing
            )
        |> Dict.fromList
        |> statusFromHeaders
        |> Maybe.withDefault { code = Other 2, message = "" }


{-| 본문 없이 실패한 응답은 상태를 헤더에 담습니다.
-}
statusFromHeaders : Dict String String -> Maybe Status
statusFromHeaders headers =
    Dict.get "grpc-status" headers
        |> Maybe.andThen String.toInt
        |> Maybe.map
            (\code ->
                { code = codeFromInt code
                , message =
                    Dict.get "grpc-message" headers
                        |> Maybe.andThen Url.percentDecode
                        |> Maybe.withDefault ""
                }
            )


{-| 응답이 하나뿐인 호출의 결과입니다. 상태가 0이고 메시지가 정확히 하나일 때만 성공입니다.
-}
unaryResult : Dict String String -> Bytes -> Result Status Bytes
unaryResult headers body =
    let
        frames =
            feed emptyStream body

        status =
            case frames.trailer of
                Just trailer ->
                    Just trailer

                Nothing ->
                    statusFromHeaders headers
    in
    case ( Maybe.map .code status, frames.messages ) of
        ( Just Ok_, [ message ] ) ->
            Ok message

        ( Just Ok_, _ ) ->
            Err { code = Other 13, message = "" }

        _ ->
            Err (Maybe.withDefault { code = Unavailable, message = "" } status)


{-| 포트는 Bytes를 나를 수 없어 숫자 목록으로 주고받습니다.
-}
fromList : List Int -> Bytes
fromList =
    List.map Encode.unsignedInt8 >> Encode.sequence >> Encode.encode


toList : Bytes -> List Int
toList bytes =
    Decode.decode
        (Decode.loop ( Bytes.width bytes, [] )
            (\( left, taken ) ->
                if left <= 0 then
                    Decode.succeed (Decode.Done (List.reverse taken))

                else
                    Decode.map (\byte -> Decode.Loop ( left - 1, byte :: taken )) Decode.unsignedInt8
            )
        )
        bytes
        |> Maybe.withDefault []
