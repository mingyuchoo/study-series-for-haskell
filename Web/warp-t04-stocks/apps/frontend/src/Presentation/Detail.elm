module Presentation.Detail exposing (view)

import Application.Stocks as Stocks exposing (Model, Msg(..))
import Domain.Format as Format
import Domain.Stock as Stock
    exposing
        ( BookLevel
        , ChartLegend
        , ChartPeriod(..)
        , DayBounds
        , OrderBook
        , Stock
        , TradeFlow
        , TradeSummary
        )
import Domain.Ticket exposing (Side(..))
import Html exposing (Html, button, div, node, span, text)
import Html.Attributes exposing (attribute, class, style, type_)
import Html.Events exposing (onClick)


view : Model -> Stock -> Bool -> Bool -> Html Msg
view model stock wide split =
    let
        footer =
            div [ class "detail-footer tabular" ]
                [ text
                    ("simulated · "
                        ++ Format.fixed 2 model.telemetry.ms
                        ++ " ms/tick · "
                        ++ String.fromInt model.telemetry.updates
                        ++ " quotes/s · "
                        ++ String.fromInt model.telemetry.fps
                        ++ " FPS"
                    )
                ]
    in
    div [ class "detail-pane" ]
        [ div [ class "detail-scroll" ]
            [ if wide && split then
                div [ class "detail-split" ]
                    [ div [ class "detail-primary" ]
                        [ viewQuote stock model.clock model.running model.moreStatsOpen model.dayBounds True
                        , viewChartBlock stock model.chartPeriod model.chartLegend model.running 340
                        , viewRangesBlock stock
                        ]
                    , div [ class "detail-secondary" ]
                        [ viewOrderBookBlock stock model.book model.bookDepth model.bookScaleMax
                        , viewTapeBlock stock model.tradeSummary
                        , viewDepthBlock model.book
                        , viewFlowBlock model.flow
                        ]
                    ]

              else
                div [ class "detail-single" ]
                    [ viewQuote stock model.clock model.running model.moreStatsOpen model.dayBounds wide
                    , viewChartBlock stock
                        model.chartPeriod
                        model.chartLegend
                        model.running
                        (if wide then
                            340

                         else
                            216
                        )
                    , viewOrderBookBlock stock model.book model.bookDepth model.bookScaleMax
                    , viewTapeBlock stock model.tradeSummary
                    , viewDepthBlock model.book
                    , viewFlowBlock model.flow
                    , viewRangesBlock stock
                    ]
            , footer
            ]
        , if wide then
            text ""

          else
            viewMobileTradeBar stock
        ]


viewQuote : Stock -> Int -> Bool -> Bool -> Maybe DayBounds -> Bool -> Html Msg
viewQuote stock clock running moreStats mBounds showTradeButtons =
    let
        q =
            stock.quote

        change =
            Stock.quoteChange q

        changePct =
            Stock.quotePercent q

        tone =
            Format.toneClass change

        avgPrice =
            if q.volume > 0 then
                q.turnover / toFloat q.volume

            else
                q.last

        amplitude =
            if q.prevClose > 0 then
                ((q.high - q.low) / q.prevClose) * 100

            else
                0

        decimals =
            if stock.tick < 0.01 then
                3

            else
                2

        hi120Text =
            mBounds
                |> Maybe.map (\b -> Format.price stock.tick b.high120)
                |> Maybe.withDefault "–"

        lo120Text =
            mBounds
                |> Maybe.map (\b -> Format.price stock.tick b.low120)
                |> Maybe.withDefault "–"
    in
    div [ class "quote-section" ]
        [ div [ class "quote-header" ]
            [ if showTradeButtons then
                span [ class "quote-code" ] [ text stock.code ]

              else
                text ""
            , span [ class "quote-name" ] [ text stock.name ]
            , span [ class "quote-sector" ] [ text (Stock.sectorLabel stock.sector) ]
            , span
                [ class
                    (if running then
                        "live-dot is-running"

                     else
                        "live-dot"
                    )
                , attribute "aria-hidden" "true"
                ]
                [ span [ class "live-dot-ring" ] []
                , span [ class "live-dot-core" ] []
                ]
            , span [ class "quote-clock tabular" ] [ text (Format.timeText True clock) ]
            ]
        , div [ class "quote-price-row" ]
            [ span [ class ("quote-last tabular " ++ tone) ] [ text (Format.price stock.tick q.last) ]
            , span
                [ class
                    ("icon icon-arrow-up quote-arrow "
                        ++ tone
                        ++ (if change < 0 then
                                " is-down"

                            else
                                ""
                           )
                    )
                ]
                []
            , div
                [ class
                    (if showTradeButtons then
                        "quote-deltas"

                     else
                        "quote-deltas is-right"
                    )
                ]
                [ span [ class ("quote-pct tabular " ++ tone) ]
                    [ text (Format.signed 2 changePct ++ "%") ]
                , span [ class ("quote-today tabular " ++ tone) ]
                    [ text (Format.signed decimals change ++ " today") ]
                ]
            , if showTradeButtons then
                div [ class "quote-trade-buttons" ]
                    [ button
                        [ type_ "button"
                        , class "btn btn-secondary btn-trade"
                        , onClick (OpenTicket Sell)
                        ]
                        [ text "Sell" ]
                    , button
                        [ type_ "button"
                        , class "btn btn-primary btn-trade"
                        , onClick (OpenTicket Buy)
                        ]
                        [ text "Buy" ]
                    ]

              else
                text ""
            ]
        , viewDayRange stock
        , div [ class "quote-stats-wrap" ]
            [ div [ class "quote-stats-grid" ]
                ([ statItem "Open" (Format.price stock.tick q.open)
                 , statItem "Prev close" (Format.price stock.tick q.prevClose)
                 , statItem "Avg price" (Format.price stock.tick avgPrice)
                 , statItem "Amplitude" (Format.fixed 2 amplitude ++ "%")
                 ]
                    ++ (if moreStats then
                            [ statItem "Volume" (Format.compact (toFloat q.volume))
                            , statItem "Turnover" (Format.compact q.turnover)
                            , statItem "120d high" hi120Text
                            , statItem "120d low" lo120Text
                            ]

                        else
                            []
                       )
                )
            , button
                [ type_ "button"
                , class "more-stats-btn"
                , attribute "aria-label"
                    (if moreStats then
                        "Fewer figures"

                     else
                        "More figures"
                    )
                , onClick ToggleMoreStats
                ]
                [ span
                    [ class
                        (if moreStats then
                            "icon icon-chevron-up"

                         else
                            "icon icon-chevron-down"
                        )
                    ]
                    []
                ]
            ]
        ]


viewDayRange : Stock -> Html Msg
viewDayRange stock =
    let
        q =
            stock.quote

        lo =
            min q.low q.prevClose

        hiRaw =
            max q.high q.prevClose

        hi =
            if hiRaw > lo then
                hiRaw

            else
                lo + stock.tick

        pctOf v =
            clamp 0 100 (((v - lo) / (hi - lo)) * 100)

        lowPct =
            pctOf q.low

        highPct =
            pctOf q.high

        prevPct =
            pctOf q.prevClose

        lastPct =
            pctOf q.last

        knobTone =
            if q.last > q.prevClose then
                "is-up"

            else if q.last < q.prevClose then
                "is-down"

            else
                "is-muted"
    in
    div [ class "day-range" ]
        [ span [ class "day-range-label tabular" ] [ text ("L " ++ Format.price stock.tick q.low) ]
        , div [ class "day-range-track" ]
            [ div [ class "day-range-rail" ] []
            , div
                [ class "day-range-span"
                , style "left" (Format.fixed 2 lowPct ++ "%")
                , style "width" (Format.fixed 2 (max 0 (highPct - lowPct)) ++ "%")
                ]
                []
            , div
                [ class "day-range-prev"
                , style "left" (Format.fixed 2 prevPct ++ "%")
                ]
                []
            , div
                [ class ("day-range-knob " ++ knobTone)
                , style "left" (Format.fixed 2 lastPct ++ "%")
                ]
                []
            ]
        , span [ class "day-range-label tabular" ] [ text ("H " ++ Format.price stock.tick q.high) ]
        ]


statItem : String -> String -> Html Msg
statItem labelText valText =
    div [ class "stat-cell" ]
        [ span [ class "stat-label" ] [ text labelText ]
        , span [ class "stat-value tabular" ] [ text valText ]
        ]


viewChartBlock : Stock -> ChartPeriod -> Maybe ChartLegend -> Bool -> Int -> Html Msg
viewChartBlock stock period mLegend running heightPx =
    let
        q =
            stock.quote

        avgPrice =
            if q.volume > 0 then
                q.turnover / toFloat q.volume

            else
                q.last

        legendPrice =
            mLegend |> Maybe.map .price |> Maybe.withDefault q.last

        legendAvg =
            mLegend |> Maybe.map .avg |> Maybe.withDefault avgPrice

        legendVol =
            mLegend |> Maybe.map .volume |> Maybe.withDefault q.volume

        fmtMa mVal =
            case mVal of
                Just v ->
                    Format.price stock.tick v

                Nothing ->
                    "–"
    in
    div [ class "section-block" ]
        [ div [ class "chart-toolbar" ]
            [ div [ class "segmented segmented-sm", attribute "role" "tablist" ]
                (List.map (periodTab period) Stock.allPeriods)
            , div [ class "chart-legend" ]
                (if period == Intraday then
                    [ legendChip (Format.toneClass (legendPrice - q.prevClose)) "Price" (Format.price stock.tick legendPrice)
                    , legendChip "tone-warn" "Avg" (Format.price stock.tick legendAvg)
                    , legendChip "tone-faint" "Vol" (Format.compact (toFloat legendVol))
                    ]

                 else
                    [ legendChip "tone-accent" "MA5" (fmtMa (mLegend |> Maybe.andThen .ma5))
                    , legendChip "tone-info" "MA10" (fmtMa (mLegend |> Maybe.andThen .ma10))
                    , legendChip "tone-warn" "MA20" (fmtMa (mLegend |> Maybe.andThen .ma20))
                    ]
                )
            ]
        , node "stock-chart"
            [ class "chart-host"
            , attribute "data-code" stock.code
            , attribute "data-period" (Stock.periodId period)
            , attribute "data-running"
                (if running then
                    "true"

                 else
                    "false"
                )
            , style "height" (String.fromInt heightPx ++ "px")
            ]
            []
        ]


periodTab : ChartPeriod -> ChartPeriod -> Html Msg
periodTab current target =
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
        , onClick (SelectChartPeriod target)
        ]
        [ text (Stock.periodLabel target) ]


legendChip : String -> String -> String -> Html Msg
legendChip colorClass labelText valText =
    span [ class "legend-chip tabular" ]
        [ span [ class ("legend-dot " ++ colorClass) ] []
        , span [ class "legend-label" ] [ text labelText ]
        , span [ class "legend-value" ] [ text valText ]
        ]


viewOrderBookBlock : Stock -> OrderBook -> Int -> Float -> Html Msg
viewOrderBookBlock stock book depth scaleMax =
    let
        askSlice =
            List.take depth book.asks

        bidSlice =
            List.take depth book.bids

        askTotals =
            Stock.cumulativeTotals askSlice

        bidTotals =
            Stock.cumulativeTotals bidSlice

        bidsTotal =
            bidTotals |> List.reverse |> List.head |> Maybe.withDefault 0

        asksTotal =
            askTotals |> List.reverse |> List.head |> Maybe.withDefault 0

        bidShare =
            if bidsTotal + asksTotal == 0 then
                0.5

            else
                toFloat bidsTotal / toFloat (bidsTotal + asksTotal)

        spread =
            Stock.bookSpread book

        askRows =
            List.map3 (\idx lvl tot -> ( idx + 1, lvl, tot ))
                (List.range 0 (List.length askSlice - 1))
                askSlice
                askTotals
                |> List.reverse

        bidRows =
            List.map3 (\idx lvl tot -> ( idx + 1, lvl, tot ))
                (List.range 0 (List.length bidSlice - 1))
                bidSlice
                bidTotals
    in
    div [ class "section-block" ]
        [ div [ class "block-head" ]
            [ span [ class "block-title" ] [ text "Order book" ]
            , button
                [ type_ "button"
                , class "depth-toggle-btn tabular"
                , attribute "aria-label"
                    (if depth == 5 then
                        "Show ten levels"

                     else
                        "Show five levels"
                    )
                , onClick ToggleBookDepth
                ]
                [ text
                    (if depth == 5 then
                        "5 → 10"

                     else
                        "10 → 5"
                    )
                ]
            ]
        , div [ class "book-balance" ]
            [ div [ class "book-balance-track" ]
                [ div
                    [ class "spring-bar is-up from-left"
                    , style "transform" ("scaleX(" ++ Format.fixed 4 bidShare ++ ")")
                    ]
                    []
                ]
            , div [ class "book-balance-labels tabular" ]
                [ span [ class "tone-up" ] [ text ("BID " ++ String.fromInt (round (bidShare * 100)) ++ "%") ]
                , span [ class "tone-faint" ] [ text ("spread " ++ Format.price stock.tick spread) ]
                , span [ class "tone-down" ] [ text (String.fromInt (round ((1 - bidShare) * 100)) ++ "% ASK") ]
                ]
            ]
        , div [ class "book-table" ]
            [ div [ class "book-cols-head tabular" ]
                [ span [ class "col-lvl" ] [ text "LVL" ]
                , span [ class "col-price" ] [ text "PRICE" ]
                , span [ class "col-size" ] [ text "SIZE" ]
                , span [ class "col-total" ] [ text "TOTAL" ]
                ]
            , div [ class "book-side" ] (List.map (viewLevelRow stock "ask" scaleMax) askRows)
            , div [ class "book-divider" ] []
            , div [ class "book-side" ] (List.map (viewLevelRow stock "bid" scaleMax) bidRows)
            ]
        ]


viewLevelRow : Stock -> String -> Float -> ( Int, BookLevel, Int ) -> Html Msg
viewLevelRow stock side scaleMax ( n, lvl, total ) =
    let
        share =
            min 1 (toFloat total / max 1 scaleMax)

        prefix =
            if side == "bid" then
                "B"

            else
                "A"

        barClass =
            if side == "bid" then
                "book-row-bar is-bid"

            else
                "book-row-bar is-ask"
    in
    div [ class "book-row tabular" ]
        [ div
            [ class barClass
            , style "transform" ("scaleX(" ++ Format.fixed 4 share ++ ")")
            ]
            []
        , span [ class "col-lvl tone-faint" ] [ text (prefix ++ String.fromInt n) ]
        , span [ class ("col-price " ++ Format.toneClass (lvl.price - stock.quote.prevClose)) ]
            [ text (Format.price stock.tick lvl.price) ]
        , span [ class "col-size" ] [ text (Format.compact (toFloat lvl.size)) ]
        , span [ class "col-total tone-faint" ] [ text (Format.compact (toFloat total)) ]
        ]


viewTapeBlock : Stock -> TradeSummary -> Html Msg
viewTapeBlock stock summary =
    div [ class "section-block" ]
        [ div [ class "block-head" ]
            [ span [ class "block-title" ] [ text "Time & sales" ]
            , span [ class "block-note tabular" ] [ text "blocks ≥ 8000" ]
            ]
        , div [ class "legend-row" ]
            [ legendChip "tone-up" "At ask" (Format.compact (toFloat summary.buys))
            , legendChip "tone-down" "At bid" (Format.compact (toFloat summary.sells))
            , legendChip "tone-accent" "Blocks" (String.fromInt summary.blocks)
            ]
        , div [ class "tape-cols-head tabular" ]
            [ span [ class "tape-col-time" ] [ text "TIME" ]
            , span [ class "tape-col-price" ] [ text "PRICE" ]
            , span [ class "tape-col-size" ] [ text "SIZE" ]
            ]
        , node "stock-tape"
            [ class "tape-host"
            , attribute "data-code" stock.code
            ]
            []
        ]


viewDepthBlock : OrderBook -> Html Msg
viewDepthBlock book =
    let
        totals =
            Stock.bookImbalance book

        imbPct =
            round (totals.imbalance * 100)

        imbStr =
            (if imbPct >= 0 then
                "+"

             else
                ""
            )
                ++ String.fromInt imbPct
                ++ "%"
    in
    div [ class "section-block" ]
        [ div [ class "block-head" ]
            [ span [ class "block-title" ] [ text "Depth" ]
            , span [ class "block-note tabular" ] [ text "±12 ticks · cumulative" ]
            ]
        , node "stock-depth" [ class "depth-host" ] []
        , div [ class "legend-row" ]
            [ legendChip "tone-up" "Bids" (Format.compact (toFloat totals.bids))
            , legendChip "tone-down" "Asks" (Format.compact (toFloat totals.asks))
            , legendChip "tone-muted" "Imbalance" imbStr
            ]
        ]


viewFlowBlock : TradeFlow -> Html Msg
viewFlowBlock flow =
    let
        maxVal =
            (flow.buy ++ flow.sell)
                |> List.maximum
                |> Maybe.withDefault 1
                |> max 1
                |> toFloat

        net =
            Stock.netTotalFlow flow

        large =
            Stock.netLargeFlow flow

        bucketDefs =
            [ ( "Small", "≤ 500" )
            , ( "Medium", "≤ 2K" )
            , ( "Large", "≤ 8K" )
            , ( "Block", "8K +" )
            ]

        rows =
            List.map3
                (\( lbl, note ) b s -> viewFlowRow lbl note b s maxVal)
                bucketDefs
                flow.buy
                flow.sell
    in
    div [ class "section-block" ]
        [ div [ class "block-head" ]
            [ span [ class "block-title" ] [ text "Trade flow" ]
            , span [ class "block-note tabular" ] [ text "sold ← · → bought" ]
            ]
        , div [ class "flow-summary tabular" ]
            [ span [ class "flow-net" ]
                [ text
                    ((if net >= 0 then
                        "+"

                      else
                        ""
                     )
                        ++ Format.compact (toFloat net)
                    )
                ]
            , span
                [ class
                    ("flow-large "
                        ++ (if large >= 0 then
                                "tone-up"

                            else
                                "tone-down"
                           )
                    )
                ]
                [ text
                    (" net · "
                        ++ (if large >= 0 then
                                "+"

                            else
                                ""
                           )
                        ++ Format.compact (toFloat large)
                        ++ " large orders"
                    )
                ]
            ]
        , div [ class "flow-rows" ] rows
        ]


viewFlowRow : String -> String -> Int -> Int -> Float -> Html Msg
viewFlowRow labelText noteText buyVal sellVal maxVal =
    let
        sellShare =
            min 1 (toFloat sellVal / maxVal)

        buyShare =
            min 1 (toFloat buyVal / maxVal)
    in
    div [ class "flow-row" ]
        [ div [ class "flow-row-head tabular" ]
            [ span [ class "flow-row-label" ]
                [ text labelText
                , span [ class "tone-faint" ] [ text (" " ++ noteText) ]
                ]
            , span [ class "tone-down" ] [ text (Format.compact (toFloat sellVal)) ]
            , span [ class "tone-faint" ] [ text "/" ]
            , span [ class "tone-up" ] [ text (Format.compact (toFloat buyVal)) ]
            ]
        , div [ class "diverging-bar is-tall" ]
            [ div [ class "diverging-half is-left" ]
                [ div
                    [ class "spring-bar is-down from-right"
                    , style "transform" ("scaleX(" ++ Format.fixed 4 sellShare ++ ")")
                    ]
                    []
                ]
            , div [ class "diverging-axis is-tall" ] []
            , div [ class "diverging-half is-right" ]
                [ div
                    [ class "spring-bar is-up from-left"
                    , style "transform" ("scaleX(" ++ Format.fixed 4 buyShare ++ ")")
                    ]
                    []
                ]
            ]
        ]


viewRangesBlock : Stock -> Html Msg
viewRangesBlock stock =
    div [ class "section-block" ]
        [ div [ class "block-head" ]
            [ span [ class "block-title" ] [ text "Ranges" ]
            , span [ class "block-note tabular" ] [ text "low → high · each second" ]
            ]
        , node "stock-ranges"
            [ class "ranges-host"
            , attribute "data-code" stock.code
            ]
            []
        ]


viewMobileTradeBar : Stock -> Html Msg
viewMobileTradeBar stock =
    let
        pct =
            Stock.quotePercent stock.quote
    in
    div [ class "mobile-trade-bar" ]
        [ div [ class "mobile-trade-quote tabular" ]
            [ span [ class "mobile-trade-price" ] [ text (Format.price stock.tick stock.quote.last) ]
            , span [ class ("mobile-trade-pct " ++ Format.toneClass pct) ]
                [ text (Format.signed 2 pct ++ "%") ]
            ]
        , button
            [ type_ "button"
            , class "btn btn-secondary btn-flex"
            , onClick (OpenTicket Sell)
            ]
            [ text "Sell" ]
        , button
            [ type_ "button"
            , class "btn btn-primary btn-flex"
            , onClick (OpenTicket Buy)
            ]
            [ text "Buy" ]
        ]
