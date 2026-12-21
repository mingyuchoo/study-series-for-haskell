module Presentation.Translations.English exposing (catalog)

import Domain.Failure exposing (Failure(..))
import Domain.Stock exposing (ChartPeriod(..), ThemeMode(..))
import Domain.Ticket exposing (Side(..))
import Presentation.Translations.Catalog exposing (Catalog)


catalog : Catalog
catalog =
    { appTitle = "Stocks"
    , back = "Back"
    , connecting = "Connecting to market stream..."
    , savedOrders = "Saved orders"
    , ordersCount = \count -> "Orders (" ++ String.fromInt count ++ ")"
    , themeName = themeName
    , themeTitle = \mode -> "Theme: " ++ themeName mode
    , switchTheme = \mode -> "Switch theme (" ++ themeName mode ++ ")"
    , languageCode = "EN"
    , switchLanguage = "Switch language to Korean"
    , accountSettings = "Account settings"
    , logOut = "Log out"
    , signIn = "Sign in"
    , signUp = "Sign up"
    , hideBreadth = "Hide breadth"
    , showBreadth = "Show breadth"
    , composite = "Composite"
    , tradingSession = "Trading session"
    , sessionDay = \sessionNo -> "Day " ++ String.fromInt sessionNo
    , breadthUp = \count -> String.fromInt count ++ " up"
    , breadthFlat = \count issues -> String.fromInt count ++ " flat · " ++ String.fromInt issues ++ " issues"
    , breadthDown = \count -> String.fromInt count ++ " down"
    , sector = sector
    , pauseUnavailable = "Pausing is only available in your own market"
    , pauseMarket = "Pause the market"
    , resumeMarket = "Resume the market"
    , nothingHere = "Nothing here right now"
    , watchlistFooter = \stats -> "Simulated, fictional companies · tick 50 ms · " ++ stats
    , detailFooter = \stats -> "simulated · " ++ stats
    , telemetry = telemetry
    , filterAll = \count -> "All " ++ String.fromInt count
    , filterGainers = \count -> "Gainers " ++ String.fromInt count
    , filterLosers = \count -> "Losers " ++ String.fromInt count
    , filterActive = "Active"
    , changeToday = \change -> change ++ " today"
    , sideVerb = sideVerb
    , statOpen = "Open"
    , statPrevClose = "Prev close"
    , statAvgPrice = "Avg price"
    , statAmplitude = "Amplitude"
    , statVolume = "Volume"
    , statTurnover = "Turnover"
    , statHigh120 = "120d high"
    , statLow120 = "120d low"
    , fewerFigures = "Fewer figures"
    , moreFigures = "More figures"
    , dayLow = \price -> "L " ++ price
    , dayHigh = \price -> "H " ++ price
    , period = period
    , legendPrice = "Price"
    , legendAvg = "Avg"
    , legendVol = "Vol"
    , orderBook = "Order book"
    , showTenLevels = "Show ten levels"
    , showFiveLevels = "Show five levels"
    , bidShare = \share -> "BID " ++ String.fromInt share ++ "%"
    , spread = \price -> "spread " ++ price
    , askShare = \share -> String.fromInt share ++ "% ASK"
    , colLevel = "LVL"
    , colPrice = "PRICE"
    , colSize = "SIZE"
    , colTotal = "TOTAL"
    , colTime = "TIME"
    , timeAndSales = "Time & sales"
    , blocksNote = "blocks ≥ 8000"
    , atAsk = "At ask"
    , atBid = "At bid"
    , blocks = "Blocks"
    , depth = "Depth"
    , depthNote = "±12 ticks · cumulative"
    , bids = "Bids"
    , asks = "Asks"
    , imbalance = "Imbalance"
    , tradeFlow = "Trade flow"
    , flowNote = "sold ← · → bought"
    , bucketSmall = "Small"
    , bucketMedium = "Medium"
    , bucketLarge = "Large"
    , bucketBlock = "Block"
    , largeOrderFlow = \amount -> " net · " ++ amount ++ " large orders"
    , ranges = "Ranges"
    , rangesNote = "low → high · each second"
    , ticketTitle = \side code -> sideVerb side ++ " " ++ code
    , ticketNote = "simulated · saved in SQLite"
    , limitPrice = "Limit price"
    , useLastPrice = \price -> "use last " ++ price
    , lowerPrice = "Lower the price"
    , raisePrice = "Raise the price"
    , quantity = "Quantity"
    , shares = \count -> count ++ " sh"
    , estimatedAmount = estimatedAmount
    , buyingPowerUsage = \share power -> share ++ "% of " ++ power ++ " buying power"
    , reviewTitle = \side count code -> sideVerb side ++ " " ++ count ++ " " ++ code
    , reviewTag = "LIMIT · DAY"
    , reviewLimit = "Limit"
    , reviewFees = "Fees (est.)"
    , reviewTotal = "Total"
    , edit = "Edit"
    , placing = "Placing..."
    , placeOrder = \side -> "Place " ++ String.toLower (sideVerb side) ++ " order"
    , reviewOrder = \side -> "Review " ++ String.toLower (sideVerb side)
    , createAccount = "Create account"
    , close = "Close"
    , fullName = "Full name"
    , fullNamePlaceholder = "Alex Kim"
    , email = "Email"
    , password = "Password"
    , passwordPlaceholder = "At least 6 characters"
    , submitting = "Submitting..."
    , guestSession = "Guest session"
    , closeOrders = "Close orders"
    , loadingOrders = "Loading saved orders..."
    , noOrders = "No simulated orders saved yet."
    , orderSideTag = String.toUpper
    , feeAndStatus = \fee status -> "Fee " ++ fee ++ " · " ++ status
    , account = "Account"
    , closeAccount = "Close account"
    , displayName = "Display name"
    , saving = "Saving..."
    , saveChanges = "Save changes"
    , deleteConfirmTitle = "Delete account permanently?"
    , deleteConfirmDetail = "Your credentials and active session will be removed."
    , cancel = "Cancel"
    , deletePermanently = "Delete permanently"
    , deleteAccount = "Delete account"
    , orderPlaced = \side -> sideVerb side ++ " order placed"
    , orderPlacedDetail = \count code price -> count ++ " " ++ code ++ " at " ++ price ++ " · saved to SQLite"
    , failure = failure
    }


themeName : ThemeMode -> String
themeName mode =
    case mode of
        ThemeSystem ->
            "Auto"

        ThemeLight ->
            "Light"

        ThemeDark ->
            "Dark"


sector : String -> String
sector sectorId =
    case sectorId of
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
            sectorId


telemetry : String -> Int -> Int -> String
telemetry milliseconds updates fps =
    milliseconds
        ++ " ms/tick · "
        ++ String.fromInt updates
        ++ " quotes/s · "
        ++ String.fromInt fps
        ++ " FPS"


sideVerb : Side -> String
sideVerb side =
    case side of
        Buy ->
            "Buy"

        Sell ->
            "Sell"


period : ChartPeriod -> String
period chartPeriod =
    case chartPeriod of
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


estimatedAmount : Side -> String
estimatedAmount side =
    case side of
        Buy ->
            "Estimated cost"

        Sell ->
            "Estimated proceeds"


failure : Failure -> String
failure reason =
    case reason of
        RequestTimedOut ->
            "Request timed out."

        NetworkUnavailable ->
            "Network error."

        InvalidUrl url ->
            "Invalid URL: " ++ url

        UnexpectedStatus statusCode ->
            "Request failed (" ++ String.fromInt statusCode ++ ")."

        UnreadableResponse detail ->
            "Unexpected server response: " ++ detail

        RejectedByServer message ->
            message

        DisplayNameMissing ->
            "Name cannot be empty."
