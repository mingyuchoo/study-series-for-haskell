module Domain.Stock exposing
    ( AuthUser
    , BookLevel
    , Breadth
    , ChartLegend
    , ChartPeriod(..)
    , DayBounds
    , OrderBook
    , Quote
    , SavedOrder
    , SectorMean
    , Stock
    , Telemetry
    , ThemeMode(..)
    , TradeFlow
    , TradeSummary
    , allPeriods
    , bookImbalance
    , bookSpread
    , cumulativeTotals
    , emptyBook
    , emptyFlow
    , emptySummary
    , indexBase
    , netLargeFlow
    , netTotalFlow
    , nextThemeMode
    , periodId
    , periodLabel
    , quoteChange
    , quotePercent
    , sectorLabel
    , themeId
    , themeLabel
    , totalIssues
    )

import Domain.Format as Format


indexBase : Float
indexBase =
    4120.55


totalIssues : Int
totalIssues =
    160


type ChartPeriod
    = Intraday
    | Minute1
    | Minute5
    | Minute15
    | Daily1D


allPeriods : List ChartPeriod
allPeriods =
    [ Intraday, Minute1, Minute5, Minute15, Daily1D ]


periodId : ChartPeriod -> String
periodId period =
    case period of
        Intraday ->
            "intraday"

        Minute1 ->
            "1m"

        Minute5 ->
            "5m"

        Minute15 ->
            "15m"

        Daily1D ->
            "1D"


periodLabel : ChartPeriod -> String
periodLabel period =
    case period of
        Intraday ->
            "Intraday"

        Minute1 ->
            "1m"

        Minute5 ->
            "5m"

        Minute15 ->
            "15m"

        Daily1D ->
            "1D"


type ThemeMode
    = ThemeSystem
    | ThemeLight
    | ThemeDark


themeId : ThemeMode -> String
themeId mode =
    case mode of
        ThemeSystem ->
            "system"

        ThemeLight ->
            "light"

        ThemeDark ->
            "dark"


themeLabel : ThemeMode -> String
themeLabel mode =
    case mode of
        ThemeSystem ->
            "Auto"

        ThemeLight ->
            "Light"

        ThemeDark ->
            "Dark"


nextThemeMode : ThemeMode -> ThemeMode
nextThemeMode mode =
    case mode of
        ThemeSystem ->
            ThemeLight

        ThemeLight ->
            ThemeDark

        ThemeDark ->
            ThemeSystem


type alias Quote =
    { last : Float
    , open : Float
    , high : Float
    , low : Float
    , prevClose : Float
    , volume : Int
    , turnover : Float
    , dir : Int
    , changedAt : Int
    }


type alias Stock =
    { code : String
    , name : String
    , sector : String
    , tick : Float
    , quote : Quote
    }


type alias Breadth =
    { up : Int
    , down : Int
    , flat : Int
    }


type alias SectorMean =
    { id : String
    , label : String
    , change : Float
    }


type alias BookLevel =
    { price : Float
    , size : Int
    }


type alias OrderBook =
    { bids : List BookLevel
    , asks : List BookLevel
    }


type alias TradeFlow =
    { buy : List Int
    , sell : List Int
    }


type alias TradeSummary =
    { buys : Int
    , sells : Int
    , blocks : Int
    }


type alias DayBounds =
    { low120 : Float
    , high120 : Float
    }


type alias ChartLegend =
    { price : Float
    , avg : Float
    , volume : Int
    , ma5 : Maybe Float
    , ma10 : Maybe Float
    , ma20 : Maybe Float
    }


type alias Telemetry =
    { ms : Float
    , updates : Int
    , fps : Int
    }


type alias AuthUser =
    { id : Int
    , name : String
    , email : String
    }


type alias SavedOrder =
    { id : Int
    , code : String
    , side : String
    , limitPrice : Float
    , quantity : Int
    , estimatedCost : Float
    , fee : Float
    , totalAmount : Float
    , status : String
    , createdAt : String
    }


emptyBook : OrderBook
emptyBook =
    { bids = [], asks = [] }


emptyFlow : TradeFlow
emptyFlow =
    { buy = [ 0, 0, 0, 0 ], sell = [ 0, 0, 0, 0 ] }


emptySummary : TradeSummary
emptySummary =
    { buys = 0, sells = 0, blocks = 0 }


quoteChange : Quote -> Float
quoteChange q =
    q.last - q.prevClose


quotePercent : Quote -> Float
quotePercent q =
    Format.percent q.last q.prevClose


sectorLabel : String -> String
sectorLabel sid =
    case sid of
        "tech" ->
            "Technology"

        "health" ->
            "Health"

        "finance" ->
            "Finance"

        "consumer" ->
            "Consumer"

        "industry" ->
            "Industrials"

        "energy" ->
            "Energy"

        _ ->
            sid


cumulativeTotals : List BookLevel -> List Int
cumulativeTotals levels =
    let
        step lvl ( running, acc ) =
            let
                next =
                    running + lvl.size
            in
            ( next, next :: acc )
    in
    levels
        |> List.foldl step ( 0, [] )
        |> Tuple.second
        |> List.reverse


bookSpread : OrderBook -> Float
bookSpread book =
    case ( book.asks, book.bids ) of
        ( a :: _, b :: _ ) ->
            max 0 (a.price - b.price)

        _ ->
            0


bookImbalance : OrderBook -> { bids : Int, asks : Int, imbalance : Float }
bookImbalance book =
    let
        bSum =
            List.sum (List.map .size book.bids)

        aSum =
            List.sum (List.map .size book.asks)

        total =
            bSum + aSum

        imb =
            if total == 0 then
                0

            else
                toFloat (bSum - aSum) / toFloat total
    in
    { bids = bSum, asks = aSum, imbalance = imb }


netTotalFlow : TradeFlow -> Int
netTotalFlow flow =
    List.sum flow.buy - List.sum flow.sell


netLargeFlow : TradeFlow -> Int
netLargeFlow flow =
    let
        largeBuy =
            flow.buy |> List.drop 2 |> List.sum

        largeSell =
            flow.sell |> List.drop 2 |> List.sum
    in
    largeBuy - largeSell
