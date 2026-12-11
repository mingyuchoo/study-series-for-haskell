module Main exposing (main)

import Application.Stocks as Stocks exposing (Effect, Flags, Model, Msg(..))
import Browser
import Infrastructure.Effects as Effects
import Infrastructure.Ports as Ports
import Json.Decode as Decode
import Presentation.AppView as AppView


main : Program Flags Model Msg
main =
    Browser.element
        { init = \flags -> execute (Stocks.initial flags)
        , update = \msg model -> execute (Stocks.update msg model)
        , view = AppView.view
        , subscriptions = subscriptions
        }


execute : ( Model, List Effect ) -> ( Model, Cmd Msg )
execute ( model, effects ) =
    ( model, Cmd.batch (List.map Effects.perform effects) )


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.batch
        [ Ports.onMarketInit (decodeOrIgnore Effects.decodeInitPayload MarketInitialized)
        , Ports.onMarketFrame (decodeOrIgnore Effects.decodeFramePayload MarketFrameReceived)
        , Ports.onMarketFocus (decodeOrIgnore Effects.decodeFocusPayload MarketFocusSynced)
        , Ports.onMarketRunning MarketRunningSynced
        , Ports.onViewportResized ViewportResized
        , Ports.onChartLegend (decodeOrIgnore Effects.decodeChartLegend ChartLegendUpdated)
        , Ports.onBannerDismiss DismissBanner
        , Ports.onEscapeKey (\() -> EscapePressed)
        ]


decodeOrIgnore : (Decode.Value -> Result Decode.Error a) -> (a -> Msg) -> Decode.Value -> Msg
decodeOrIgnore decoder toMsg val =
    case decoder val of
        Ok decoded ->
            toMsg decoded

        Err _ ->
            CommandFinished (Ok ())
