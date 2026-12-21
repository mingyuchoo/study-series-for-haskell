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
import Presentation.Translations as Translations exposing (Translations)


view : Model -> Bool -> Html Msg
view model wide =
    let
        totalCount =
            List.length model.stockOrder

        rows =
            List.filterMap (\c -> Dict.get c model.stocks) model.visibleOrder

        t =
            Translations.forLanguage model.language
    in
    div [ class "watchlist-pane" ]
        [ MarketStrip.view t
            model.composite
            model.sessionNo
            model.clock
            model.marketControllable
            model.running
            model.breadthOpen
            model.breadth
            model.sectors
        , div [ class "filter-bar" ]
            [ viewSegmentedFilter t model.filter totalCount model.gainersCount model.losersCount ]
        , div [ class "watchlist-scroll" ]
            [ if List.isEmpty rows then
                div [ class "watchlist-empty" ] [ text t.nothingHere ]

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
                    (t.watchlistFooter
                        (t.telemetry
                            (Format.fixed 2 model.telemetry.ms)
                            model.telemetry.updates
                            model.telemetry.fps
                        )
                    )
                ]
            ]
        ]


viewSegmentedFilter : Translations -> WatchlistFilter -> Int -> Int -> Int -> Html Msg
viewSegmentedFilter t activeFilter totalCount upCount downCount =
    div [ class "segmented segmented-sm", attribute "role" "tablist" ]
        [ filterButton activeFilter FilterAll (t.filterAll totalCount)
        , filterButton activeFilter FilterGainers (t.filterGainers upCount)
        , filterButton activeFilter FilterLosers (t.filterLosers downCount)
        , filterButton activeFilter FilterActive t.filterActive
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
