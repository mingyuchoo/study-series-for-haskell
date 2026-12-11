module Domain.Filter exposing
    ( WatchlistFilter(..)
    , countGainersLosers
    , filterAndOrderStocks
    , filterLabel
    )

import Domain.Stock as Stock exposing (Stock)


type WatchlistFilter
    = FilterAll
    | FilterGainers
    | FilterLosers
    | FilterActive


filterLabel : WatchlistFilter -> String
filterLabel f =
    case f of
        FilterAll ->
            "All"

        FilterGainers ->
            "Gainers"

        FilterLosers ->
            "Losers"

        FilterActive ->
            "Active"


countGainersLosers : List Stock -> { up : Int, down : Int }
countGainersLosers stocks =
    let
        step s acc =
            let
                pct =
                    Stock.quotePercent s.quote
            in
            if pct > 0 then
                { acc | up = acc.up + 1 }

            else if pct < 0 then
                { acc | down = acc.down + 1 }

            else
                acc
    in
    List.foldl step { up = 0, down = 0 } stocks


filterAndOrderStocks : WatchlistFilter -> List Stock -> List Stock
filterAndOrderStocks flt stocks =
    case flt of
        FilterAll ->
            stocks

        FilterGainers ->
            stocks
                |> List.filter (\s -> Stock.quotePercent s.quote > 0)
                |> List.sortBy (\s -> negate (Stock.quotePercent s.quote))

        FilterLosers ->
            stocks
                |> List.filter (\s -> Stock.quotePercent s.quote < 0)
                |> List.sortBy (\s -> Stock.quotePercent s.quote)

        FilterActive ->
            stocks
                |> List.sortBy (\s -> negate s.quote.turnover)
                |> List.take 10
