module Presentation.Translations.Catalog exposing (Catalog)

import Domain.Failure exposing (Failure)
import Domain.Stock exposing (ChartPeriod, ThemeMode)
import Domain.Ticket exposing (Side)


type alias Catalog =
    { appTitle : String
    , back : String
    , connecting : String
    , savedOrders : String
    , ordersCount : Int -> String
    , themeName : ThemeMode -> String
    , themeTitle : ThemeMode -> String
    , switchTheme : ThemeMode -> String
    , languageCode : String
    , switchLanguage : String
    , accountSettings : String
    , logOut : String
    , signIn : String
    , signUp : String
    , hideBreadth : String
    , showBreadth : String
    , composite : String
    , tradingSession : String
    , sessionDay : Int -> String
    , breadthUp : Int -> String
    , breadthFlat : Int -> Int -> String
    , breadthDown : Int -> String
    , sector : String -> String
    , pauseUnavailable : String
    , pauseMarket : String
    , resumeMarket : String
    , nothingHere : String
    , watchlistFooter : String -> String
    , detailFooter : String -> String
    , telemetry : String -> Int -> Int -> String
    , filterAll : Int -> String
    , filterGainers : Int -> String
    , filterLosers : Int -> String
    , filterActive : String
    , changeToday : String -> String
    , sideVerb : Side -> String
    , statOpen : String
    , statPrevClose : String
    , statAvgPrice : String
    , statAmplitude : String
    , statVolume : String
    , statTurnover : String
    , statHigh120 : String
    , statLow120 : String
    , fewerFigures : String
    , moreFigures : String
    , dayLow : String -> String
    , dayHigh : String -> String
    , period : ChartPeriod -> String
    , legendPrice : String
    , legendAvg : String
    , legendVol : String
    , orderBook : String
    , showTenLevels : String
    , showFiveLevels : String
    , bidShare : Int -> String
    , spread : String -> String
    , askShare : Int -> String
    , colLevel : String
    , colPrice : String
    , colSize : String
    , colTotal : String
    , colTime : String
    , timeAndSales : String
    , blocksNote : String
    , atAsk : String
    , atBid : String
    , blocks : String
    , depth : String
    , depthNote : String
    , bids : String
    , asks : String
    , imbalance : String
    , tradeFlow : String
    , flowNote : String
    , bucketSmall : String
    , bucketMedium : String
    , bucketLarge : String
    , bucketBlock : String
    , largeOrderFlow : String -> String
    , ranges : String
    , rangesNote : String
    , ticketTitle : Side -> String -> String
    , ticketNote : String
    , limitPrice : String
    , useLastPrice : String -> String
    , lowerPrice : String
    , raisePrice : String
    , quantity : String
    , shares : String -> String
    , estimatedAmount : Side -> String
    , buyingPowerUsage : String -> String -> String
    , reviewTitle : Side -> String -> String -> String
    , reviewTag : String
    , reviewLimit : String
    , reviewFees : String
    , reviewTotal : String
    , edit : String
    , placing : String
    , placeOrder : Side -> String
    , reviewOrder : Side -> String
    , createAccount : String
    , close : String
    , fullName : String
    , fullNamePlaceholder : String
    , email : String
    , password : String
    , passwordPlaceholder : String
    , submitting : String
    , guestSession : String
    , closeOrders : String
    , loadingOrders : String
    , noOrders : String
    , orderSideTag : String -> String
    , feeAndStatus : String -> String -> String
    , account : String
    , closeAccount : String
    , displayName : String
    , saving : String
    , saveChanges : String
    , deleteConfirmTitle : String
    , deleteConfirmDetail : String
    , cancel : String
    , deletePermanently : String
    , deleteAccount : String
    , orderPlaced : Side -> String
    , orderPlacedDetail : String -> String -> String -> String
    , failure : Failure -> String
    }
