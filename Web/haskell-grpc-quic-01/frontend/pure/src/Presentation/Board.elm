module Presentation.Board exposing (view)

{-| 같은 ViewModel이면 항상 같은 화면이 나옵니다.
-}

import Application.Board exposing (Message(..))
import Domain.Task exposing (Task)
import Html exposing (Html, a, button, dd, div, dl, dt, form, h1, h2, header, input, label, li, main_, p, section, small, span, strong, text)
import Html.Attributes exposing (attribute, autocomplete, class, disabled, for, href, id, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit)
import Html.Keyed
import Html.Lazy
import Presentation.ViewModel exposing (Card, Column, ViewModel, toColumns)


view : ViewModel -> Html Message
view model =
    main_ []
        (header []
            [ h1 [] [ text "Taskboard" ]
            , dl []
                [ fact "연결" [ class ("connection " ++ model.connection.class), attribute "role" "status" ] model.connection.label
                , fact "사용자" [] model.caller
                , fact "전송" [] model.protocol
                ]
            , if model.canSignOut then
                button [ type_ "button", onClick SignOutRequested ] [ text "로그아웃" ]

              else
                text ""
            ]
            :: (if model.signedOut then
                    [ signIn ]

                else
                    workspace model
               )
        )


fact : String -> List (Html.Attribute Message) -> String -> Html Message
fact name attributes content =
    div [] [ dt [] [ text name ], dd attributes [ text content ] ]


signIn : Html Message
signIn =
    section [ class "sign-in" ]
        [ h2 [] [ text "로그인이 필요합니다" ]
        , p [] [ text "이 서버가 신뢰하는 클라이언트 인증서로 로그인합니다. 브라우저가 물으면 인증서를 선택하세요." ]
        , a [ class "primary", href "/login" ] [ text "인증서로 로그인" ]
        ]


workspace : ViewModel -> List (Html Message)
workspace model =
    [ form [ onSubmit DraftSubmitted ]
        [ label [ for "title" ] [ text "새 작업" ]
        , input [ id "title", value model.draft, autocomplete False, onInput DraftChanged ] []
        , button [ type_ "submit", class "primary", disabled model.creating ] [ text "추가" ]
        ]
    , case model.notice of
        Just notice ->
            p [ class "notice", attribute "role" "alert" ]
                [ text notice
                , button [ type_ "button", onClick NoticeDismissed ] [ text "닫기" ]
                ]

        Nothing ->
            text ""
    , Html.Lazy.lazy2 columnsView model.tasks model.busyIds
    ]


columnsView : List Task -> List String -> Html Message
columnsView tasks busyIds =
    div [ class "columns" ] (List.map columnView (toColumns tasks busyIds))


columnView : Column -> Html Message
columnView column =
    let
        heading =
            "column-" ++ column.key
    in
    section [ attribute "aria-labelledby" heading ]
        [ h2 [ id heading ]
            [ text (column.label ++ " ")
            , span [] [ text (String.fromInt (List.length column.cards)) ]
            ]
        , if List.isEmpty column.cards then
            p [ class "empty" ] [ text "작업이 없습니다" ]

          else
            Html.Keyed.ul [] (List.map (\card -> ( card.id, cardView card )) column.cards)
        ]


cardView : Card -> Html Message
cardView card =
    let
        busy =
            if card.busy then
                "true"

            else
                "false"

        move { status, label } =
            button
                [ type_ "button"
                , disabled card.busy
                , attribute "aria-label" (card.title ++ ": " ++ label ++ "(으)로 이동")
                , onClick (MoveRequested card.id status)
                ]
                [ text label ]

        remove =
            button
                [ type_ "button"
                , class "danger"
                , disabled card.busy
                , attribute "aria-label" (card.title ++ ": 삭제")
                , onClick (DeleteRequested card.id)
                ]
                [ text "삭제" ]
    in
    li [ attribute "aria-busy" busy ]
        [ strong [] [ text card.title ]
        , small [] [ text card.createdBy ]
        , div [ class "actions" ] (List.map move card.moves ++ [ remove ])
        ]
