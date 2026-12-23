port module Ports exposing (observeProtocol, protocolObserved, renewSession, renewalFinished, startWatch, watchChunk, watchClosed)

{-| Elm이 직접 할 수 없는 브라우저 기능입니다. 구현은 static/main.js에 있습니다.
-}


{-| 이전 Watch는 취소하고 새로 시작합니다.
-}
port startWatch : { id : Int, path : String, body : List Int } -> Cmd msg


port watchChunk : ({ id : Int, bytes : List Int } -> msg) -> Sub msg


{-| status는 본문 없이 실패한 응답의 헤더에 있던 값입니다. 연결하지 못했으면 null입니다.
-}
port watchClosed : ({ id : Int, status : Maybe Int } -> msg) -> Sub msg


port renewSession : () -> Cmd msg


port renewalFinished : (() -> msg) -> Sub msg


{-| 서비스 이름이 들어간 요청이 실제로 사용한 HTTP 버전(h2, h3 등)을 알려 달라고 합니다.
-}
port observeProtocol : String -> Cmd msg


port protocolObserved : (String -> msg) -> Sub msg
