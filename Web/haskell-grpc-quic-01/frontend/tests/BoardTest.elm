module BoardTest exposing (suite)

import Application.Board as Board exposing (Command(..), Connection(..), Message(..), State)
import Domain.Task as Task exposing (Status(..), Task, TaskEvent(..))
import Expect
import Html.Attributes as Attributes
import Presentation.Board
import Presentation.ViewModel exposing (toColumns, toViewModel)
import Test exposing (Test, describe, test)
import Test.Html.Event as Event
import Test.Html.Query as Query
import Test.Html.Selector as Selector


task : Task
task =
    { id = "1", title = "QUIC", status = Todo, createdBy = "alice", createdAt = 1, version = 1 }


base : State
base =
    let
        ( state, _ ) =
            Board.initial
    in
    { state | tasks = [ task ], connection = Live }


play : List Message -> State -> State
play messages state =
    List.foldl (\message current -> Tuple.first (Board.update message current)) state messages


commands : Message -> State -> List Command
commands message state =
    Tuple.second (Board.update message state)


expired : Message
expired =
    WatchEnded { unauthenticated = True }


dropped : Message
dropped =
    WatchEnded { unauthenticated = False }


suite : Test
suite =
    describe "보드"
        [ describe "applyEvent"
            [ test "늦게 도착한 옛 버전은 무시한다" <|
                \_ ->
                    let
                        tasks =
                            [ { task | version = 3, status = Done } ]
                    in
                    Task.applyEvent (Saved { task | version = 2 }) tasks |> Expect.equal tasks
            , test "추가, 갱신, 삭제, 스냅샷을 반영한다" <|
                \_ ->
                    let
                        added =
                            Task.applyEvent (Saved { task | id = "2" }) [ task ]

                        moved =
                            { task | version = 2, status = Done }
                    in
                    [ added
                    , Task.applyEvent (Saved moved) added
                    , Task.applyEvent (Deleted "1") added
                    , Task.applyEvent (Snapshot []) added
                    ]
                        |> Expect.equal
                            [ [ task, { task | id = "2" } ], [ moved, { task | id = "2" } ], [ { task | id = "2" } ], [] ]
            ]
        , test "제목 길이는 코드 포인트로 센다" <|
            \_ ->
                List.map Task.titleError [ String.repeat 100 "😀", String.repeat 101 "가", "  " ]
                    |> Expect.equal [ Nothing, Just "제목은 100자 이하여야 합니다 (현재 101자)", Just "제목을 입력해 주세요" ]
        , describe "update"
            [ test "제출은 Create를 만들고 중복 제출을 막는다" <|
                \_ ->
                    let
                        ( sent, first ) =
                            Board.update DraftSubmitted { base | draft = " 공부 " }
                    in
                    ( first, commands DraftSubmitted sent ) |> Expect.equal ( [ Create "공부" ], [] )
            , test "빈 제목은 보내지 않고 이유를 알린다" <|
                \_ ->
                    Board.update DraftSubmitted base
                        |> Expect.equal ( { base | notice = Just "제목을 입력해 주세요" }, [] )
            , test "실패하면 입력을 보존하고, 성공하면 비운다" <|
                \_ ->
                    let
                        after result =
                            play [ DraftSubmitted, CreateFinished result ] { base | draft = "공부" }
                    in
                    ( after (Err "x"), after (Ok ()) )
                        |> Expect.equal ( { base | draft = "공부", notice = Just "x" }, base )
            , test "이동은 본 버전을 함께 보내고 처리 중에는 다시 보내지 않는다" <|
                \_ ->
                    let
                        ( busy, first ) =
                            Board.update (MoveRequested "1" Done) base
                    in
                    Expect.all
                        [ \_ -> first |> Expect.equal [ ChangeStatus { id = "1", version = 1, status = Done } ]
                        , \_ -> commands (MoveRequested "1" Done) busy |> Expect.equal []
                        , \_ -> commands (DeleteRequested "1") busy |> Expect.equal []
                        , \_ -> play [ ChangeFinished "1" (Err "충돌") ] busy |> Expect.equal { base | notice = Just "충돌" }
                        ]
                        ()
            , test "끊기면 간격을 늘려 재시도하고, 이벤트가 오면 초기화한다" <|
                \_ ->
                    let
                        ( once, first ) =
                            Board.update dropped base

                        ( twice, second ) =
                            Board.update dropped once
                    in
                    Expect.all
                        [ \_ -> ( first, second ) |> Expect.equal ( [ RetryAfter 1000 ], [ RetryAfter 2000 ] )
                        , \_ -> Board.retryDelay 50 |> Expect.equal 15000
                        , \_ -> play [ TaskEventReceived (Snapshot [ task ]) ] twice |> Expect.equal base
                        , \_ -> commands (TaskEventReceived (Snapshot [])) twice |> Expect.equal [ Identify ]
                        ]
                        ()
            ]
        , describe "세션"
            [ test "만료되면 한 번만 조용히 갱신하고, 그래도 안 되면 로그인을 요청한다" <|
                \_ ->
                    let
                        ( renewing, first ) =
                            Board.update expired base

                        ( retrying, second ) =
                            Board.update RenewalFinished renewing

                        ( out, third ) =
                            Board.update expired retrying
                    in
                    ( [ first, second, third ], out.connection, out.tasks )
                        |> Expect.equal ( [ [ RenewSession ], [ Watch, Identify ], [] ], SignedOut, [] )
            , test "다시 연결되면 다음 만료 때 또 갱신할 수 있고, 쓰던 내용은 남는다" <|
                \_ ->
                    let
                        state =
                            play [ expired, RenewalFinished, TaskEventReceived (Snapshot [ task ]) ] { base | draft = "쓰는 중" }
                    in
                    ( state.draft, state.connection, commands expired state )
                        |> Expect.equal ( "쓰는 중", Live, [ RenewSession ] )
            , test "로그아웃한 뒤에는 늦은 이벤트로 되살아나지 않는다" <|
                \_ ->
                    let
                        out =
                            play [ SignOutFinished (Ok ()) ] base
                    in
                    Expect.all
                        [ \_ -> Board.update (TaskEventReceived (Saved task)) out |> Expect.equal ( out, [] )
                        , \_ -> Board.update expired out |> Expect.equal ( out, [] )
                        , \_ -> (toViewModel out).signedOut |> Expect.equal True
                        ]
                        ()
            ]
        , describe "화면"
            [ test "상태별 열과 가능한 이동을 만든다" <|
                \_ ->
                    let
                        model =
                            toViewModel { base | protocol = Just "h3" }

                        columns =
                            toColumns model.tasks model.busyIds
                    in
                    ( model.protocol
                    , List.map (.cards >> List.length) columns
                    , List.concatMap .cards columns |> List.concatMap .moves |> List.map .status
                    )
                        |> Expect.equal ( "gRPC-Web, HTTP/3 (QUIC)", [ 1, 0, 0 ], [ Doing, Done ] )
            , test "버튼을 누르면 이동을 요청한다" <|
                \_ ->
                    Presentation.Board.view (toViewModel base)
                        |> Query.fromHtml
                        |> Query.find [ Selector.attribute (Attributes.attribute "aria-label" "QUIC: 완료(으)로 이동") ]
                        |> Event.simulate Event.click
                        |> Event.expect (MoveRequested "1" Done)
            , test "로그아웃하면 로그인 링크를 보여 준다" <|
                \_ ->
                    Presentation.Board.view (toViewModel (play [ SignOutFinished (Ok ()) ] base))
                        |> Query.fromHtml
                        |> Query.find [ Selector.tag "a" ]
                        |> Query.has [ Selector.attribute (Attributes.href "/login"), Selector.text "인증서로 로그인" ]
            ]
        ]
