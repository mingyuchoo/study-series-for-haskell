module Main exposing (main)

{-| 순수 영역이 돌려준 Command를 실제로 실행하는 유일한 곳입니다. 결과는 Message로 되돌립니다.
-}

import Application.Board as Board exposing (Command(..), Message(..), State)
import Browser
import Bytes exposing (Bytes)
import Html
import Interface.GrpcWeb as GrpcWeb
import Interface.TaskCodec as TaskCodec
import Interface.WatchStream as WatchStream exposing (WatchStream)
import Ports
import Presentation.Board
import Presentation.ViewModel exposing (toViewModel)
import Process
import Task
import TaskApi


type alias Model =
    { state : State, watchCount : Int, watch : WatchStream }


type Msg
    = BoardMsg Message
    | WatchChunk { id : Int, bytes : List Int }
    | WatchClosed { id : Int, status : Maybe Int }
    | Ignored


main : Program () Model Msg
main =
    Browser.element
        { init =
            \() ->
                let
                    ( state, commands ) =
                        Board.initial
                in
                run commands { state = state, watchCount = 0, watch = WatchStream.start 0 }
        , update = update
        , view = \{ state } -> Html.map BoardMsg (Presentation.Board.view (toViewModel state))
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Ports.watchChunk WatchChunk
                    , Ports.watchClosed WatchClosed
                    , Ports.renewalFinished (\() -> BoardMsg RenewalFinished)
                    , Ports.protocolObserved (ProtocolObserved >> BoardMsg)
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        BoardMsg message ->
            dispatch [ message ] model

        WatchChunk chunk ->
            fromStream (WatchStream.receive chunk model.watch) model

        WatchClosed reason ->
            fromStream (WatchStream.closed reason model.watch) model

        Ignored ->
            ( model, Cmd.none )


fromStream : ( WatchStream, List Message ) -> Model -> ( Model, Cmd Msg )
fromStream ( watch, messages ) model =
    dispatch messages { model | watch = watch }


dispatch : List Message -> Model -> ( Model, Cmd Msg )
dispatch messages model =
    let
        step message ( state, commands ) =
            Tuple.mapSecond ((++) commands) (Board.update message state)

        ( next, todo ) =
            List.foldl step ( model.state, [] ) messages
    in
    run todo { model | state = next }


run : List Command -> Model -> ( Model, Cmd Msg )
run commands model =
    let
        step command ( current, effects ) =
            Tuple.mapSecond (\effect -> effect :: effects) (execute command current)
    in
    List.foldl step ( model, [] ) commands
        |> Tuple.mapSecond (List.reverse >> Cmd.batch)


execute : Command -> Model -> ( Model, Cmd Msg )
execute command model =
    case command of
        Watch ->
            let
                id =
                    model.watchCount + 1
            in
            ( { model | watchCount = id, watch = WatchStream.start id }
            , Ports.startWatch
                { id = id
                , path = TaskApi.path "WatchTasks"
                , body = GrpcWeb.toList (GrpcWeb.frame TaskCodec.emptyRequest)
                }
            )

        Identify ->
            ( model
            , TaskApi.call "WhoAmI" TaskCodec.emptyRequest <|
                \result ->
                    -- 연결 상태는 Watch가 알려 주므로 실패를 화면에 따로 띄우지 않습니다.
                    Result.toMaybe result
                        |> Maybe.andThen TaskCodec.identityFromResponse
                        |> Maybe.map (Identified >> BoardMsg)
                        |> Maybe.withDefault Ignored
            )

        ObserveProtocol ->
            ( model, Ports.observeProtocol TaskCodec.service )

        RenewSession ->
            ( model, Ports.renewSession () )

        SignOut ->
            ( model, perform "SignOut" TaskCodec.emptyRequest SignOutFinished )

        RetryAfter delay ->
            ( model, Task.perform (\() -> BoardMsg RetryDue) (Process.sleep (toFloat delay)) )

        Create title ->
            ( model, perform "CreateTask" (TaskCodec.createRequest title) CreateFinished )

        ChangeStatus change ->
            ( model, perform "ChangeTaskStatus" (TaskCodec.changeRequest change) (ChangeFinished change.id) )

        Remove id ->
            ( model, perform "DeleteTask" (TaskCodec.deleteRequest id) (ChangeFinished id) )


{-| 바뀐 내용은 Watch로 오므로 응답에서는 성공했는지만 봅니다.
-}
perform : String -> Bytes -> (Result String () -> Message) -> Cmd Msg
perform method request toMessage =
    TaskApi.call method request <|
        \result ->
            result
                |> Result.map (always ())
                |> Result.mapError GrpcWeb.describeFailure
                |> toMessage
                |> BoardMsg
