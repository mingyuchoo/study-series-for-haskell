module Presentation.ViewModel exposing (Card, Column, ViewModel, toColumns, toViewModel)

{-| 상태를 화면에 그대로 찍을 수 있는 글자와 목록으로 바꿉니다.
-}

import Application.Board exposing (Connection(..), State)
import Domain.Task as Task exposing (Status(..), Task)


type alias Card =
    { id : String
    , title : String
    , createdBy : String
    , busy : Bool
    , moves : List { status : Status, label : String }
    }


type alias Column =
    { key : String, label : String, cards : List Card }


{-| 목록은 toColumns로 바꾸기 전의 값 그대로 둡니다. 그래야 목록과 무관한 변화(입력란의 글자 등)에서
화면이 같은 값임을 알아보고 보드를 다시 만들지 않습니다.
-}
type alias ViewModel =
    { tasks : List Task
    , busyIds : List String
    , connection : { class : String, label : String }
    , signedOut : Bool
    , canSignOut : Bool
    , caller : String
    , protocol : String
    , draft : String
    , creating : Bool
    , notice : Maybe String
    }


statusText : Status -> { key : String, label : String }
statusText status =
    case status of
        Todo ->
            { key = "todo", label = "할 일" }

        Doing ->
            { key = "doing", label = "진행 중" }

        Done ->
            { key = "done", label = "완료" }


connectionText : Connection -> { class : String, label : String }
connectionText connection =
    case connection of
        Connecting ->
            { class = "connecting", label = "연결 중" }

        Live ->
            { class = "live", label = "실시간 연결됨" }

        Reconnecting ->
            { class = "reconnecting", label = "다시 연결 중" }

        SignedOut ->
            { class = "signedOut", label = "로그아웃됨" }


protocolLabel : String -> String
protocolLabel protocol =
    case protocol of
        "h3" ->
            "HTTP/3 (QUIC)"

        "h2" ->
            "HTTP/2 (TCP)"

        "http/1.1" ->
            "HTTP/1.1 (TCP)"

        other ->
            other


toViewModel : State -> ViewModel
toViewModel state =
    { tasks = state.tasks
    , busyIds = state.busyIds
    , connection = connectionText state.connection
    , signedOut = state.connection == SignedOut
    , canSignOut = state.identity |> Maybe.map .hasSession |> Maybe.withDefault False
    , caller =
        case ( state.identity, state.connection ) of
            ( Just { commonName }, _ ) ->
                commonName

            ( Nothing, SignedOut ) ->
                "없음"

            ( Nothing, _ ) ->
                "확인 중"
    , protocol =
        state.protocol
            |> Maybe.map (\protocol -> "gRPC-Web, " ++ protocolLabel protocol)
            |> Maybe.withDefault "확인 중"
    , draft = state.draft
    , creating = state.creating
    , notice = state.notice
    }


toColumns : List Task -> List String -> List Column
toColumns tasks busyIds =
    List.map (toColumn tasks busyIds) Task.statuses


toColumn : List Task -> List String -> Status -> Column
toColumn tasks busyIds status =
    let
        { key, label } =
            statusText status
    in
    { key = key
    , label = label
    , cards =
        tasks
            |> List.filter (\task -> task.status == status)
            |> List.sortBy (\task -> ( task.createdAt, task.id ))
            |> List.map
                (\{ id, title, createdBy } ->
                    { id = id
                    , title = title
                    , createdBy = createdBy
                    , busy = List.member id busyIds
                    , moves =
                        Task.statuses
                            |> List.filter ((/=) status)
                            |> List.map (\next -> { status = next, label = (statusText next).label })
                    }
                )
    }
