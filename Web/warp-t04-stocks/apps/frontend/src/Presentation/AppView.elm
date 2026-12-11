module Presentation.AppView exposing (view)

import Application.Stocks as Stocks exposing (AuthFormMode(..), Model, Msg(..))
import Domain.Stock as Stock exposing (ThemeMode(..))
import Html exposing (Html, button, div, header, main_, span, text)
import Html.Attributes exposing (attribute, class, title, type_)
import Html.Events exposing (onClick)
import Presentation.Detail as Detail
import Presentation.Modals as Modals
import Presentation.Watchlist as Watchlist


view : Model -> Html Msg
view model =
    let
        wide =
            Stocks.isWide model

        split =
            Stocks.isSplit model

        showMobileDetail =
            not wide && model.mobileDetailOpen

        mStock =
            Stocks.currentStock model
    in
    div [ class "app-shell" ]
        [ viewTopBar model showMobileDetail
        , main_ [ class "app-workspace" ]
            [ if wide then
                div [ class "desktop-split" ]
                    [ div [ class "desktop-left" ] [ Watchlist.view model True ]
                    , div [ class "desktop-right" ]
                        [ case mStock of
                            Just stock ->
                                Detail.view model stock True split

                            Nothing ->
                                div [ class "watchlist-empty" ] [ text "Connecting to market stream..." ]
                        ]
                    ]

              else if showMobileDetail then
                case mStock of
                    Just stock ->
                        Detail.view model stock False False

                    Nothing ->
                        Watchlist.view model False

              else
                Watchlist.view model False
            ]
        , Modals.viewBanner model.banner
        , case mStock of
            Just stock ->
                Modals.viewTicketModal stock model.ticket wide

            Nothing ->
                text ""
        , Modals.viewAuthModal model.authModal
        , Modals.viewProfileModal model.authUser model.profileModal
        , Modals.viewOrdersModal model
        ]


viewTopBar : Model -> Bool -> Html Msg
viewTopBar model showMobileDetail =
    let
        themeIcon =
            case model.themeMode of
                ThemeSystem ->
                    "icon-monitor"

                ThemeLight ->
                    "icon-sun"

                ThemeDark ->
                    "icon-moon"
    in
    header [ class "page-header" ]
        [ div [ class "page-header-left" ]
            [ if showMobileDetail then
                button
                    [ type_ "button"
                    , class "header-back-btn"
                    , onClick CloseMobileDetail
                    ]
                    [ span [ class "icon icon-back" ] []
                    , span [] [ text "Back" ]
                    ]

              else
                text ""
            , span [ class "page-header-title" ]
                [ text
                    (if showMobileDetail then
                        model.selectedCode

                     else
                        "Stocks"
                    )
                ]
            ]
        , div [ class "page-header-right" ]
            [ if showMobileDetail then
                button
                    [ type_ "button"
                    , class
                        (if model.running then
                            "icon-pill"

                         else
                            "icon-pill is-accent"
                        )
                    , attribute "aria-label"
                        (if model.running then
                            "Pause the market"

                         else
                            "Resume the market"
                        )
                    , onClick ToggleRunning
                    ]
                    [ span
                        [ class
                            (if model.running then
                                "icon icon-pause"

                             else
                                "icon icon-play"
                            )
                        ]
                        []
                    ]

              else
                text ""
            , button
                [ type_ "button"
                , class "header-chip tabular"
                , attribute "aria-label" "Saved orders"
                , onClick ToggleOrdersModal
                ]
                [ span [ class "icon icon-receipt" ] []
                , span [] [ text ("Orders (" ++ String.fromInt (List.length model.orders) ++ ")") ]
                ]
            , button
                [ type_ "button"
                , class "header-chip"
                , title ("Theme: " ++ Stock.themeLabel model.themeMode)
                , attribute "aria-label" ("Switch theme (" ++ Stock.themeLabel model.themeMode ++ ")")
                , onClick CycleTheme
                ]
                [ span [ class ("icon " ++ themeIcon) ] []
                , span [ class "hide-xs" ] [ text (Stock.themeLabel model.themeMode) ]
                ]
            , case model.authUser of
                Just user ->
                    div [ class "auth-bar" ]
                        [ button
                            [ type_ "button"
                            , class "auth-user-pill"
                            , attribute "aria-label" "Account settings"
                            , onClick OpenProfileModal
                            ]
                            [ span [ class "icon icon-user" ] []
                            , span [ class "auth-user-name" ] [ text user.name ]
                            ]
                        , button
                            [ type_ "button"
                            , class "header-chip"
                            , onClick LogoutClicked
                            ]
                            [ text "Log out" ]
                        ]

                Nothing ->
                    div [ class "auth-bar" ]
                        [ button
                            [ type_ "button"
                            , class "header-chip"
                            , onClick (OpenAuthModal ModeSignIn)
                            ]
                            [ text "Sign in" ]
                        , button
                            [ type_ "button"
                            , class "header-chip is-accent"
                            , onClick (OpenAuthModal ModeSignUp)
                            ]
                            [ text "Sign up" ]
                        ]
            ]
        ]
