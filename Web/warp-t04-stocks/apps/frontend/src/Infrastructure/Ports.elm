port module Infrastructure.Ports exposing
    ( connectMarketStream
    , onBannerDismiss
    , onChartLegend
    , onEscapeKey
    , onMarketFocus
    , onMarketFrame
    , onMarketInit
    , onMarketRunning
    , onViewportResized
    , scheduleBannerDismiss
    , syncCanvasFocus
    , syncCanvasPeriod
    , syncCanvasTheme
    , syncLanguage
    )

import Json.Decode as Decode


port connectMarketStream : String -> Cmd msg


port syncCanvasTheme : String -> Cmd msg


port syncLanguage : String -> Cmd msg


port syncCanvasFocus : String -> Cmd msg


port syncCanvasPeriod : String -> Cmd msg


port scheduleBannerDismiss : Int -> Cmd msg


port onMarketInit : (Decode.Value -> msg) -> Sub msg


port onMarketFrame : (Decode.Value -> msg) -> Sub msg


port onMarketFocus : (Decode.Value -> msg) -> Sub msg


port onMarketRunning : (Bool -> msg) -> Sub msg


port onViewportResized : (Int -> msg) -> Sub msg


port onChartLegend : (Decode.Value -> msg) -> Sub msg


port onBannerDismiss : (Int -> msg) -> Sub msg


port onEscapeKey : (() -> msg) -> Sub msg
