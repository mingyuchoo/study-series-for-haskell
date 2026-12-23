module Application.Board exposing (Command(..), Connection(..), Identity, Message(..), State, initial, retryDelay, update)

{-| 화면의 상태와, 메시지를 받았을 때의 다음 상태를 정합니다.
-}

import Domain.Task as Task exposing (Status, Task, TaskEvent(..))


type alias Identity =
    { commonName : String, transport : String, hasSession : Bool }


type Connection
    = Connecting
    | Live
    | Reconnecting
    | SignedOut


type alias State =
    { tasks : List Task
    , connection : Connection
    , failedAttempts : Int

    -- 마지막으로 연결된 뒤 세션 갱신을 이미 시도했는지. 갱신이 무한히 반복되는 것을 막습니다.
    , renewalTried : Bool
    , draft : String
    , creating : Bool
    , busyIds : List String
    , notice : Maybe String
    , identity : Maybe Identity
    , protocol : Maybe String
    }


type Message
    = DraftChanged String
    | DraftSubmitted
    | MoveRequested String Status
    | DeleteRequested String
    | NoticeDismissed
    | CreateFinished (Result String ())
    | ChangeFinished String (Result String ())
    | TaskEventReceived TaskEvent
    | WatchEnded { unauthenticated : Bool }
    | RenewalFinished
    | SignOutRequested
    | SignOutFinished (Result String ())
    | RetryDue
    | Identified Identity
    | ProtocolObserved String


{-| 부작용을 실행하지 않고 "무엇을 해야 하는지"만 값으로 표현합니다. Elm의 Cmd는 들여다볼 수
없어서 테스트에서 비교할 수 있는 타입을 따로 둡니다.
-}
type Command
    = Watch
    | Identify
    | ObserveProtocol
    | RenewSession
    | SignOut
    | RetryAfter Int
    | Create String
    | ChangeStatus { id : String, version : Int, status : Status }
    | Remove String


initial : ( State, List Command )
initial =
    ( { tasks = []
      , connection = Connecting
      , failedAttempts = 0
      , renewalTried = False
      , draft = ""
      , creating = False
      , busyIds = []
      , notice = Nothing
      , identity = Nothing
      , protocol = Nothing
      }
    , [ ObserveProtocol, Watch, Identify ]
    )


{-| 밀리초. 1초에서 시작해 두 배씩, 최대 15초까지 늘립니다.
-}
retryDelay : Int -> Int
retryDelay failedAttempts =
    min 15000 (1000 * 2 ^ min 10 failedAttempts)


signedOut : State -> State
signedOut state =
    let
        ( fresh, _ ) =
            initial
    in
    { fresh | connection = SignedOut, protocol = state.protocol }


release : String -> State -> State
release id state =
    { state | busyIds = List.filter ((/=) id) state.busyIds }


update : Message -> State -> ( State, List Command )
update message state =
    case ( state.connection, message ) of
        ( _, ProtocolObserved protocol ) ->
            ( { state | protocol = Just protocol }, [] )

        -- 로그아웃한 뒤 늦게 도착한 소식은 무시합니다.
        ( SignedOut, _ ) ->
            ( state, [] )

        _ ->
            updateSignedIn message state


updateSignedIn : Message -> State -> ( State, List Command )
updateSignedIn message state =
    case message of
        DraftChanged draft ->
            ( { state | draft = draft }, [] )

        DraftSubmitted ->
            if state.creating then
                ( state, [] )

            else
                case Task.titleError state.draft of
                    Just notice ->
                        ( { state | notice = Just notice }, [] )

                    Nothing ->
                        ( { state | creating = True, notice = Nothing }, [ Create (String.trim state.draft) ] )

        CreateFinished (Ok ()) ->
            ( { state | creating = False, draft = "" }, [] )

        CreateFinished (Err reason) ->
            ( { state | creating = False, notice = Just reason }, [] )

        MoveRequested id status ->
            case List.filter (\task -> task.id == id) state.tasks of
                task :: _ ->
                    if task.status == status || List.member id state.busyIds then
                        ( state, [] )

                    else
                        ( { state | busyIds = state.busyIds ++ [ id ], notice = Nothing }
                        , [ ChangeStatus { id = id, version = task.version, status = status } ]
                        )

                [] ->
                    ( state, [] )

        DeleteRequested id ->
            if List.member id state.busyIds then
                ( state, [] )

            else
                ( { state | busyIds = state.busyIds ++ [ id ], notice = Nothing }, [ Remove id ] )

        -- 목록은 Watch 스트림으로만 바뀝니다. 개별 응답은 진행 표시만 해제합니다.
        ChangeFinished id (Ok ()) ->
            ( release id state, [] )

        ChangeFinished id (Err reason) ->
            ( release id { state | notice = Just reason }, [] )

        NoticeDismissed ->
            ( { state | notice = Nothing }, [] )

        TaskEventReceived event ->
            ( { state
                | connection = Live
                , failedAttempts = 0
                , renewalTried = False
                , tasks = Task.applyEvent event state.tasks
              }
            , -- 첫 시도에서 서버가 꺼져 있었다면 신원을 아직 모릅니다.
              case ( event, state.connection, state.identity ) of
                ( Snapshot _, Reconnecting, Nothing ) ->
                    [ Identify ]

                _ ->
                    []
            )

        WatchEnded { unauthenticated } ->
            if not unauthenticated then
                ( { state | connection = Reconnecting, failedAttempts = state.failedAttempts + 1 }
                , [ RetryAfter (retryDelay state.failedAttempts) ]
                )

            else if state.renewalTried then
                ( signedOut state, [] )

            else
                ( { state | connection = Connecting, renewalTried = True }, [ RenewSession ] )

        RetryDue ->
            ( state, [ Watch ] )

        -- 갱신의 성공 여부는 알 수 없습니다. 다시 연결해 보면 드러납니다.
        RenewalFinished ->
            ( state, [ Watch, Identify ] )

        SignOutRequested ->
            ( state, [ SignOut ] )

        SignOutFinished (Ok ()) ->
            ( signedOut state, [] )

        SignOutFinished (Err reason) ->
            ( { state | notice = Just reason }, [] )

        Identified identity ->
            ( { state | identity = Just identity }, [] )

        ProtocolObserved protocol ->
            ( { state | protocol = Just protocol }, [] )
