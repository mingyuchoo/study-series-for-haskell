module Presentation.AppView exposing (view)

import Application.Stocks as Stocks exposing (AuthFormMode(..), Model, Msg(..))
import Domain.Language as Language
import Domain.Stock exposing (ThemeMode(..))
import Html exposing (Html, button, div, header, main_, span, text)
import Html.Attributes exposing (attribute, class, title, type_)
import Html.Events exposing (onClick)
import Presentation.Detail as Detail
import Presentation.MarketStrip as MarketStrip
import Presentation.Modals as Modals
import Presentation.Translations as Translations exposing (Translations)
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

        t =
            Translations.forLanguage model.language
    in
    div [ class "app-shell" ]
        [ viewTopBar t model showMobileDetail
        , main_ [ class "app-workspace" ]
            [ if wide then
                div [ class "desktop-split" ]
                    [ div [ class "desktop-left" ] [ Watchlist.view model True ]
                    , div [ class "desktop-right" ]
                        [ case mStock of
                            Just stock ->
                                Detail.view model stock True split

                            Nothing ->
                                div [ class "watchlist-empty" ] [ text t.connecting ]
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
        , Modals.viewBanner t model.banner
        , case mStock of
            Just stock ->
                Modals.viewTicketModal t stock model.ticket wide

            Nothing ->
                text ""
        , Modals.viewAuthModal t model.authModal
        , Modals.viewProfileModal t model.authUser model.profileModal
        , Modals.viewOrdersModal t model
        ]


viewTopBar : Translations -> Model -> Bool -> Html Msg
viewTopBar t model showMobileDetail =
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
                    , span [] [ text t.back ]
                    ]

              else
                text ""
            , span [ class "page-header-title" ]
                [ text
                    (if showMobileDetail then
                        model.selectedCode

                     else
                        t.appTitle
                    )
                ]
            ]
        , div [ class "page-header-right" ]
            [ if showMobileDetail then
                MarketStrip.runningToggle t model.marketControllable model.running

              else
                text ""
            , button
                [ type_ "button"
                , class "header-chip tabular"
                , attribute "aria-label" t.savedOrders
                , onClick ToggleOrdersModal
                ]
                [ span [ class "icon icon-receipt" ] []
                , span [] [ text (t.ordersCount (List.length model.orders)) ]
                ]
            , button
                [ type_ "button"
                , class "header-chip"
                , title (t.themeTitle model.themeMode)
                , attribute "aria-label" (t.switchTheme model.themeMode)
                , onClick CycleTheme
                ]
                [ span [ class ("icon " ++ themeIcon) ] []
                , span [ class "hide-xs" ] [ text (t.themeName model.themeMode) ]
                ]
            , if showMobileDetail then
                text ""

              else
                button
                    [ type_ "button"
                    , class "header-chip tabular"
                    , title t.switchLanguage
                    , attribute "aria-label" t.switchLanguage
                    , attribute "data-language" (Language.languageId model.language)
                    , onClick ToggleLanguage
                    ]
                    [ text t.languageCode ]
            , case model.authUser of
                Just user ->
                    div [ class "auth-bar" ]
                        [ button
                            [ type_ "button"
                            , class "auth-user-pill"
                            , attribute "aria-label" t.accountSettings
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
                            [ text t.logOut ]
                        ]

                Nothing ->
                    div [ class "auth-bar" ]
                        [ button
                            [ type_ "button"
                            , class "header-chip"
                            , onClick (OpenAuthModal ModeSignIn)
                            ]
                            [ text t.signIn ]
                        , button
                            [ type_ "button"
                            , class "header-chip is-accent"
                            , onClick (OpenAuthModal ModeSignUp)
                            ]
                            [ text t.signUp ]
                        ]
            ]
        ]
