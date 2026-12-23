module Interface.WatchStream exposing (WatchStream, closed, receive, start)

{-| Watch 응답을 조각이 오는 대로 해석합니다. 스트림마다 번호를 붙여, 끊긴 스트림이 늦게 보낸
조각을 새 스트림의 것으로 착각하지 않게 합니다.
-}

import Application.Board exposing (Message(..))
import Bytes exposing (Bytes)
import Interface.GrpcWeb as GrpcWeb exposing (Code(..))
import Interface.TaskCodec as TaskCodec


type WatchStream
    = WatchStream { id : Int, open : Bool, buffer : Bytes }


start : Int -> WatchStream
start id =
    WatchStream { id = id, open = True, buffer = GrpcWeb.emptyStream }


receive : { id : Int, bytes : List Int } -> WatchStream -> ( WatchStream, List Message )
receive chunk (WatchStream stream) =
    if chunk.id /= stream.id || not stream.open then
        ( WatchStream stream, [] )

    else
        let
            frames =
                GrpcWeb.feed stream.buffer (GrpcWeb.fromList chunk.bytes)

            events =
                List.map TaskCodec.eventFromResponse frames.messages

            end =
                if List.member Nothing events then
                    [ WatchEnded { unauthenticated = False } ]

                else
                    case frames.trailer of
                        Just { code } ->
                            [ WatchEnded { unauthenticated = code == Unauthenticated } ]

                        Nothing ->
                            []
        in
        ( WatchStream { stream | buffer = frames.rest, open = List.isEmpty end }
        , List.map TaskEventReceived (List.filterMap (Maybe.withDefault Nothing) events) ++ end
        )


{-| 연결이 닫혔을 때. 이미 끝을 알렸다면 아무 일도 하지 않습니다.
-}
closed : { id : Int, status : Maybe Int } -> WatchStream -> ( WatchStream, List Message )
closed { id, status } (WatchStream stream) =
    if id /= stream.id || not stream.open then
        ( WatchStream stream, [] )

    else
        ( WatchStream { stream | open = False }
        , [ WatchEnded { unauthenticated = Maybe.map GrpcWeb.codeFromInt status == Just Unauthenticated } ]
        )
