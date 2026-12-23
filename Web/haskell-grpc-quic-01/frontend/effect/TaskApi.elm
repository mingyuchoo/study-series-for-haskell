module TaskApi exposing (call, path)

{-| 응답이 하나뿐인 gRPC-Web 호출입니다. 세션 쿠키는 HttpOnly라서 브라우저가 알아서 보냅니다.
-}

import Bytes exposing (Bytes)
import Dict
import Http
import Interface.GrpcWeb as GrpcWeb exposing (Code(..), Status)
import Interface.TaskCodec as TaskCodec


path : String -> String
path method =
    "/" ++ TaskCodec.service ++ "/" ++ method


call : String -> Bytes -> (Result Status Bytes -> msg) -> Cmd msg
call method message toMsg =
    Http.request
        { method = "POST"
        , headers = [ Http.header "X-Grpc-Web" "1", Http.header "Grpc-Timeout" "10S" ]
        , url = path method
        , body = Http.bytesBody "application/grpc-web+proto" (GrpcWeb.frame message)
        , expect = Http.expectBytesResponse toMsg fromResponse
        , timeout = Just 10000
        , tracker = Nothing
        }


fromResponse : Http.Response Bytes -> Result Status Bytes
fromResponse response =
    case response of
        Http.GoodStatus_ { headers } body ->
            GrpcWeb.unaryResult (Dict.fromList (List.map (Tuple.mapFirst String.toLower) (Dict.toList headers))) body

        Http.Timeout_ ->
            Err { code = DeadlineExceeded, message = "" }

        _ ->
            Err { code = Unavailable, message = "" }
