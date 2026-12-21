module Presentation.MarketStrip exposing (runningToggle, view)

import Application.Stocks as Stocks exposing (Msg(..))
import Domain.Format as Format
import Domain.Stock as Stock exposing (Breadth, SectorMean)
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attr exposing (attribute, class, disabled, style, title, type_)
import Html.Events exposing (onClick)
import Html.Lazy as Lazy
import Presentation.Translations exposing (Translations)


view : Translations -> Float -> Int -> Int -> Bool -> Bool -> Bool -> Breadth -> List SectorMean -> Html Msg
view t composite sessionNo clock controllable running breadthOpen breadth sectors =
    let
        changePct =
            ((composite - Stock.indexBase) / Stock.indexBase) * 100
    in
    div [ class "market-strip-wrap" ]
        [ div [ class "market-strip" ]
            [ button
                [ type_ "button"
                , class "market-strip-toggle"
                , attribute "aria-expanded" (boolStr breadthOpen)
                , attribute "aria-label"
                    (if breadthOpen then
                        t.hideBreadth

                     else
                        t.showBreadth
                    )
                , onClick ToggleBreadth
                ]
                [ span [ class "ms-label" ] [ text t.composite ]
                , span [ class "ms-level tabular" ] [ text (Format.grouped 2 composite) ]
                , span [ class ("ms-change tabular " ++ Format.toneClass changePct) ]
                    [ text (Format.signed 2 changePct ++ "%") ]
                , span
                    [ class
                        (if breadthOpen then
                            "icon icon-chevron ms-chevron is-open"

                         else
                            "icon icon-chevron ms-chevron"
                        )
                    ]
                    []
                ]
            , span [ class "ms-meta" ]
                [ span [ class "ms-session tabular", title t.tradingSession ]
                    [ text (t.sessionDay sessionNo) ]
                , span [ class "ms-clock tabular" ] [ text (Format.timeText True clock) ]
                ]
            , runningToggle t controllable running
            ]
        , if breadthOpen then
            Lazy.lazy3 viewBreadth t breadth sectors

          else
            text ""
        ]


viewBreadth : Translations -> Breadth -> List SectorMean -> Html Msg
viewBreadth t breadth sectors =
    let
        maxAbs =
            sectors
                |> List.map (.change >> abs)
                |> List.maximum
                |> Maybe.withDefault 0.5
                |> max 0.5

        scale =
            maxAbs * 1.1
    in
    div [ class "breadth-panel" ]
        [ div [ class "breadth-bar-group" ]
            [ div [ class "breadth-bar" ]
                [ div
                    [ class "breadth-seg is-up"
                    , style "flex-grow" (String.fromInt (max 0 breadth.up))
                    ]
                    []
                , div
                    [ class "breadth-seg is-flat"
                    , style "flex-grow" (String.fromInt (max 0 breadth.flat))
                    ]
                    []
                , div
                    [ class "breadth-seg is-down"
                    , style "flex-grow" (String.fromInt (max 0 breadth.down))
                    ]
                    []
                ]
            , div [ class "breadth-counts tabular" ]
                [ span [ class "tone-up" ] [ text (t.breadthUp breadth.up) ]
                , span [ class "tone-faint" ]
                    [ text (t.breadthFlat breadth.flat Stock.totalIssues) ]
                , span [ class "tone-down" ] [ text (t.breadthDown breadth.down) ]
                ]
            ]
        , div [ class "sector-bars" ] (List.map (viewSectorBar t scale) sectors)
        ]


viewSectorBar : Translations -> Float -> SectorMean -> Html Msg
viewSectorBar t scale sec =
    let
        share =
            min 1 (abs sec.change / scale)

        negShare =
            if sec.change < 0 then
                share

            else
                0

        posShare =
            if sec.change > 0 then
                share

            else
                0
    in
    div [ class "sector-row" ]
        [ span [ class "sector-label" ] [ text (t.sector sec.id) ]
        , div [ class "diverging-bar" ]
            [ div [ class "diverging-half is-left" ]
                [ div
                    [ class "spring-bar is-down from-right"
                    , style "transform" ("scaleX(" ++ Format.fixed 4 negShare ++ ")")
                    ]
                    []
                ]
            , div [ class "diverging-axis" ] []
            , div [ class "diverging-half is-right" ]
                [ div
                    [ class "spring-bar is-up from-left"
                    , style "transform" ("scaleX(" ++ Format.fixed 4 posShare ++ ")")
                    ]
                    []
                ]
            ]
        , span [ class ("sector-val tabular " ++ Format.toneClass sec.change) ]
            [ text (Format.signed 2 sec.change ++ "%") ]
        ]


boolStr : Bool -> String
boolStr b =
    if b then
        "true"

    else
        "false"


runningToggle : Translations -> Bool -> Bool -> Html Msg
runningToggle t controllable running =
    button
        [ type_ "button"
        , class
            (if running then
                "icon-pill"

             else
                "icon-pill is-accent"
            )
        , disabled (not controllable)
        , attribute "aria-label" (runningLabel t controllable running)
        , title (runningLabel t controllable running)
        , onClick ToggleRunning
        ]
        [ span
            [ class
                (if running then
                    "icon icon-pause"

                 else
                    "icon icon-play"
                )
            ]
            []
        ]


runningLabel : Translations -> Bool -> Bool -> String
runningLabel t controllable running =
    if not controllable then
        t.pauseUnavailable

    else if running then
        t.pauseMarket

    else
        t.resumeMarket
