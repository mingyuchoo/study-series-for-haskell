module Infrastructure.Effects exposing
    ( decodeChartLegend
    , decodeFocusPayload
    , decodeFramePayload
    , decodeInitPayload
    , perform
    )

import Application.Stocks as Stocks exposing (Effect(..), MarketFramePayload, MarketInitPayload, Msg)
import Domain.Language as Language
import Domain.Stock as Stock
    exposing
        ( BookLevel
        , Breadth
        , ChartLegend
        , DayBounds
        , OrderBook
        , Quote
        , SectorMean
        , Stock
        , TradeFlow
        , TradeSummary
        )
import Infrastructure.Api as Api
import Infrastructure.Ports as Ports
import Json.Decode as Decode exposing (Decoder)


perform : Effect -> Cmd Msg
perform effect =
    case effect of
        ConnectMarketStream initialFocus ->
            Ports.connectMarketStream initialFocus

        SendPauseCommand shouldRun ->
            Api.postPause shouldRun

        SyncCanvasTheme themeMode ->
            Ports.syncCanvasTheme (Stock.themeId themeMode)

        SyncLanguage language ->
            Ports.syncLanguage (Language.languageId language)

        SyncCanvasFocus code ->
            Ports.syncCanvasFocus code

        SyncCanvasPeriod period ->
            Ports.syncCanvasPeriod (Stock.periodId period)

        FetchCurrentUser ->
            Api.fetchCurrentUser

        FetchOrders ->
            Api.fetchOrders

        PostOrder req ->
            Api.postOrder req

        PostRegister req ->
            Api.postRegister req

        PostLogin req ->
            Api.postLogin req

        PostLogout ->
            Api.postLogout

        PutUserName uid newName ->
            Api.putUserName uid newName

        DeleteUserAccount uid ->
            Api.deleteUserAccount uid

        ScheduleBannerDismiss seq ->
            Ports.scheduleBannerDismiss seq


decodeInitPayload : Decode.Value -> Result Decode.Error MarketInitPayload
decodeInitPayload =
    Decode.decodeValue initPayloadDecoder


decodeFramePayload : Decode.Value -> Result Decode.Error MarketFramePayload
decodeFramePayload =
    Decode.decodeValue framePayloadDecoder


decodeFocusPayload : Decode.Value -> Result Decode.Error { focused : String, book : OrderBook, flow : TradeFlow }
decodeFocusPayload =
    Decode.decodeValue focusPayloadDecoder


decodeChartLegend : Decode.Value -> Result Decode.Error ChartLegend
decodeChartLegend =
    Decode.decodeValue chartLegendDecoder


andMap : Decoder a -> Decoder (a -> b) -> Decoder b
andMap =
    Decode.map2 (|>)


initPayloadDecoder : Decoder MarketInitPayload
initPayloadDecoder =
    Decode.succeed MarketInitPayload
        |> andMap (Decode.field "owner" Decode.string)
        |> andMap (Decode.field "sessionNo" Decode.int)
        |> andMap (Decode.field "clock" Decode.int)
        |> andMap (Decode.field "ticks" Decode.int)
        |> andMap (Decode.field "running" Decode.bool)
        |> andMap (Decode.field "composite" Decode.float)
        |> andMap (Decode.field "focused" Decode.string)
        |> andMap (Decode.field "breadth" breadthDecoder)
        |> andMap (Decode.field "sectors" (Decode.list sectorMeanDecoder))
        |> andMap (Decode.field "book" orderBookDecoder)
        |> andMap (Decode.field "flow" tradeFlowDecoder)
        |> andMap (Decode.field "stocks" (Decode.list stockDecoder))


framePayloadDecoder : Decoder MarketFramePayload
framePayloadDecoder =
    Decode.succeed MarketFramePayload
        |> andMap (Decode.field "clock" Decode.int)
        |> andMap (Decode.field "ticks" Decode.int)
        |> andMap (Decode.field "composite" Decode.float)
        |> andMap (Decode.field "quotes" (Decode.list quotePairDecoder))
        |> andMap (Decode.field "book" (Decode.nullable orderBookDecoder))
        |> andMap (Decode.field "tradeSummary" (Decode.nullable tradeSummaryDecoder))
        |> andMap (Decode.field "pulse" (Decode.nullable pulseDecoder))
        |> andMap (Decode.field "fps" Decode.int)
        |> andMap (Decode.field "dayBounds" (Decode.nullable dayBoundsDecoder))
        |> andMap (Decode.field "chartLegend" (Decode.nullable chartLegendDecoder))


focusPayloadDecoder : Decoder { focused : String, book : OrderBook, flow : TradeFlow }
focusPayloadDecoder =
    Decode.map3 (\f b fl -> { focused = f, book = b, flow = fl })
        (Decode.field "focused" Decode.string)
        (Decode.field "book" orderBookDecoder)
        (Decode.field "flow" tradeFlowDecoder)


quotePairDecoder : Decoder ( String, Quote )
quotePairDecoder =
    Decode.map2 Tuple.pair
        (Decode.index 0 Decode.string)
        (Decode.index 1 quoteDecoder)


stockDecoder : Decoder Stock
stockDecoder =
    Decode.map5 Stock
        (Decode.field "code" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "sector" Decode.string)
        (Decode.field "tick" Decode.float)
        (Decode.field "q" quoteDecoder)


quoteDecoder : Decoder Quote
quoteDecoder =
    Decode.succeed Quote
        |> andMap (Decode.field "last" Decode.float)
        |> andMap (Decode.field "open" Decode.float)
        |> andMap (Decode.field "high" Decode.float)
        |> andMap (Decode.field "low" Decode.float)
        |> andMap (Decode.field "prevClose" Decode.float)
        |> andMap (Decode.field "volume" Decode.int)
        |> andMap (Decode.field "turnover" Decode.float)
        |> andMap (Decode.field "dir" Decode.int)
        |> andMap (Decode.field "changedAt" Decode.int)


breadthDecoder : Decoder Breadth
breadthDecoder =
    Decode.map3 Breadth
        (Decode.field "up" Decode.int)
        (Decode.field "down" Decode.int)
        (Decode.field "flat" Decode.int)


sectorMeanDecoder : Decoder SectorMean
sectorMeanDecoder =
    Decode.map3 SectorMean
        (Decode.field "id" Decode.string)
        (Decode.field "label" Decode.string)
        (Decode.field "change" Decode.float)


orderBookDecoder : Decoder OrderBook
orderBookDecoder =
    Decode.map2 OrderBook
        (Decode.field "bids" (Decode.list bookLevelDecoder))
        (Decode.field "asks" (Decode.list bookLevelDecoder))


bookLevelDecoder : Decoder BookLevel
bookLevelDecoder =
    Decode.map2 BookLevel
        (Decode.index 0 Decode.float)
        (Decode.index 1 Decode.int)


tradeFlowDecoder : Decoder TradeFlow
tradeFlowDecoder =
    Decode.map2 TradeFlow
        (Decode.field "buy" (Decode.list Decode.int))
        (Decode.field "sell" (Decode.list Decode.int))


tradeSummaryDecoder : Decoder TradeSummary
tradeSummaryDecoder =
    Decode.map3 TradeSummary
        (Decode.field "buys" Decode.int)
        (Decode.field "sells" Decode.int)
        (Decode.field "blocks" Decode.int)


pulseDecoder :
    Decoder
        { count : Int
        , breadth : Breadth
        , sectors : List SectorMean
        , flow : Maybe TradeFlow
        , updates : Int
        , ms : Float
        }
pulseDecoder =
    Decode.succeed
        (\c b s fl u m ->
            { count = c
            , breadth = b
            , sectors = s
            , flow = fl
            , updates = u
            , ms = m
            }
        )
        |> andMap (Decode.field "count" Decode.int)
        |> andMap (Decode.field "breadth" breadthDecoder)
        |> andMap (Decode.field "sectors" (Decode.list sectorMeanDecoder))
        |> andMap (Decode.field "flow" (Decode.nullable tradeFlowDecoder))
        |> andMap (Decode.field "updates" Decode.int)
        |> andMap (Decode.field "ms" Decode.float)


dayBoundsDecoder : Decoder DayBounds
dayBoundsDecoder =
    Decode.map2 DayBounds
        (Decode.field "low120" Decode.float)
        (Decode.field "high120" Decode.float)


chartLegendDecoder : Decoder ChartLegend
chartLegendDecoder =
    Decode.succeed ChartLegend
        |> andMap (Decode.field "price" Decode.float)
        |> andMap (Decode.field "avg" Decode.float)
        |> andMap (Decode.field "volume" Decode.int)
        |> andMap (Decode.field "ma5" (Decode.nullable Decode.float))
        |> andMap (Decode.field "ma10" (Decode.nullable Decode.float))
        |> andMap (Decode.field "ma20" (Decode.nullable Decode.float))
