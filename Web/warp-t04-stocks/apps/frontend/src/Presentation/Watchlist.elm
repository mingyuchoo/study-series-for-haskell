module Presentation.Watchlist exposing (view)

import Application.Stocks as Stocks exposing (Model, Msg(..))
import Dict
import Domain.Filter as Filter exposing (WatchlistFilter(..))
import Domain.Format as Format
import Domain.Stock as Stock exposing (Stock)
import Html exposing (Html, button, div, node, span, text)
import Html.Attributes exposing (attribute, class, type_)
import Html.Events exposing (onClick)
import Html.Keyed as Keyed
import Html.Lazy as Lazy
import Presentation.MarketStrip as MarketStrip


view : Model -> Bool -> Html Msg
view model wide =
    let
        totalCount =
            List.length model.stockOrder

        rows =
            List.filterMap (\c -> Dict.get c model.stocks) model.visibleOrder
    in
    div [ class "watchlist-pane" ]
        [ MarketStrip.view
            model.composite
            model.sessionNo
            model.clock
            model.marketControllable
            model.running
            model.breadthOpen
            model.breadth
            model.sectors
        , div [ class "filter-bar" ]
            [ viewSegmentedFilter model.filter totalCount model.gainersCount model.losersCount ]
        , div [ class "watchlist-scroll" ]
            [ if List.isEmpty rows then
                div [ class "watchlist-empty" ] [ text "Nothing here right now" ]

              else
                Keyed.node "div"
                    [ class "watchlist-rows" ]
                    (List.indexedMap
                        (\idx stock ->
                            ( stock.code
                            , Lazy.lazy4 viewStockRow
                                stock
                                (idx == 0)
                                wide
                                (wide && model.selectedCode == stock.code)
                            )
                        )
                        rows
                    )
            , div [ class "watchlist-footer tabular" ]
                [ text
                    ("Simulated, fictional companies · tick 50 ms · "
                        ++ Format.fixed 2 model.telemetry.ms
                        ++ " ms/tick · "
                        ++ String.fromInt model.telemetry.updates
                        ++ " quotes/s · "
                        ++ String.fromInt model.telemetry.fps
                        ++ " FPS"
                    )
                ]
            ]
        ]


viewSegmentedFilter : WatchlistFilter -> Int -> Int -> Int -> Html Msg
viewSegmentedFilter activeFilter totalCount upCount downCount =
    div [ class "segmented segmented-sm", attribute "role" "tablist" ]
        [ filterButton activeFilter FilterAll ("All " ++ String.fromInt totalCount)
        , filterButton activeFilter FilterGainers ("Gainers " ++ String.fromInt upCount)
        , filterButton activeFilter FilterLosers ("Losers " ++ String.fromInt downCount)
        , filterButton activeFilter FilterActive "Active"
        ]


filterButton : WatchlistFilter -> WatchlistFilter -> String -> Html Msg
filterButton current target labelText =
    button
        [ type_ "button"
        , class
            (if current == target then
                "segmented-item is-active"

             else
                "segmented-item"
            )
        , attribute "role" "tab"
        , attribute "aria-selected"
            (if current == target then
                "true"

             else
                "false"
            )
        , onClick (SelectFilter target)
        ]
        [ text labelText ]


viewStockRow : Stock -> Bool -> Bool -> Bool -> Html Msg
viewStockRow stock isFirst wide isActive =
    let
        changePct =
            Stock.quotePercent stock.quote

        rowClass =
            if isActive then
                "stock-row is-active"

            else if wide then
                "stock-row is-wide"

            else
                "stock-row"
    in
    button
        [ type_ "button"
        , class rowClass
        , attribute "aria-label" stock.name
        , attribute "aria-pressed"
            (if isActive then
                "true"

             else
                "false"
            )
        , onClick (SelectStock stock.code)
        ]
        [ if isFirst then
            text ""

          else
            span [ class "stock-row-divider" ] []
        , div [ class "stock-row-ident" ]
            [ span [ class "stock-row-code" ] [ text stock.code ]
            , span [ class "stock-row-name" ] [ text stock.name ]
            ]
        , node "stock-sparkline"
            [ class "sparkline-host"
            , attribute "data-code" stock.code
            , attribute "aria-hidden" "true"
            ]
            []
        , div [ class "stock-row-quote tabular" ]
            [ span [ class "stock-row-price" ] [ text (Format.price stock.tick stock.quote.last) ]
            , span [ class ("stock-row-pct " ++ Format.toneClass changePct) ]
                [ text (Format.signed 2 changePct ++ "%") ]
            ]
        ]
