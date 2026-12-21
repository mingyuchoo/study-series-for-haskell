module Application.Stocks exposing
    ( AuthFormMode(..)
    , AuthModalState
    , BannerState
    , Effect(..)
    , Flags
    , MarketFramePayload
    , MarketInitPayload
    , Model
    , Msg(..)
    , ProfileModalState
    , currentStock
    , initial
    , isSplit
    , isWide
    , update
    )

import Dict exposing (Dict)
import Domain.Failure exposing (Failure(..))
import Domain.Filter as Filter exposing (WatchlistFilter(..))
import Domain.Language as Language exposing (Language)
import Domain.Stock as Stock
    exposing
        ( AuthUser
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
        )
import Domain.Ticket as Ticket exposing (Side(..), TicketState)


type alias Flags =
    { viewportWidth : Int
    , themePref : String
    , languagePref : String
    }


type alias MarketInitPayload =
    { owner : String
    , sessionNo : Int
    , clock : Int
    , ticks : Int
    , running : Bool
    , composite : Float
    , focused : String
    , breadth : Breadth
    , sectors : List SectorMean
    , book : OrderBook
    , flow : TradeFlow
    , stocks : List Stock
    }


type alias MarketFramePayload =
    { clock : Int
    , ticks : Int
    , composite : Float
    , quotes : List ( String, Quote )
    , book : Maybe OrderBook
    , tradeSummary : Maybe TradeSummary
    , pulse :
        Maybe
            { count : Int
            , breadth : Breadth
            , sectors : List SectorMean
            , flow : Maybe TradeFlow
            , updates : Int
            , ms : Float
            }
    , fps : Int
    , dayBounds : Maybe DayBounds
    , chartLegend : Maybe ChartLegend
    }


type AuthFormMode
    = ModeSignIn
    | ModeSignUp


type alias AuthModalState =
    { open : Bool
    , mode : AuthFormMode
    , name : String
    , email : String
    , password : String
    , submitting : Bool
    , error : Maybe Failure
    }


type alias ProfileModalState =
    { open : Bool
    , name : String
    , submitting : Bool
    , confirmDelete : Bool
    , error : Maybe Failure
    }


type alias BannerState =
    { visible : Bool
    , side : Side
    , code : String
    , quantity : Int
    , limitPrice : Float
    , tick : Float
    , seq : Int
    }


type alias Model =
    { marketControllable : Bool
    , sessionNo : Int
    , connected : Bool
    , viewportWidth : Int
    , themeMode : ThemeMode
    , language : Language
    , clock : Int
    , ticks : Int
    , running : Bool
    , composite : Float
    , breadthOpen : Bool
    , breadth : Breadth
    , sectors : List SectorMean
    , stockOrder : List String
    , stocks : Dict String Stock
    , filter : WatchlistFilter
    , visibleOrder : List String
    , gainersCount : Int
    , losersCount : Int
    , selectedCode : String
    , mobileDetailOpen : Bool
    , moreStatsOpen : Bool
    , chartPeriod : ChartPeriod
    , chartLegend : Maybe ChartLegend
    , dayBounds : Maybe DayBounds
    , book : OrderBook
    , bookDepth : Int
    , bookScaleMax : Float
    , tradeSummary : TradeSummary
    , flow : TradeFlow
    , telemetry : Telemetry
    , ticket : TicketState
    , banner : BannerState
    , authUser : Maybe AuthUser
    , authModal : AuthModalState
    , profileModal : ProfileModalState
    , ordersOpen : Bool
    , orders : List SavedOrder
    , ordersLoading : Bool
    }


type Msg
    = MarketInitialized MarketInitPayload
    | MarketFrameReceived MarketFramePayload
    | MarketFocusSynced { focused : String, book : OrderBook, flow : TradeFlow }
    | MarketRunningSynced Bool
    | ViewportResized Int
    | ToggleBreadth
    | ToggleRunning
    | SelectFilter WatchlistFilter
    | SelectStock String
    | CloseMobileDetail
    | ToggleMoreStats
    | SelectChartPeriod ChartPeriod
    | ChartLegendUpdated ChartLegend
    | ToggleBookDepth
    | OpenTicket Side
    | CloseTicket
    | SetTicketSide Side
    | NudgeTicketLimit Int
    | UseLastPrice
    | SetTicketQuantity Int
    | SetTicketReview Bool
    | SubmitOrder
    | OrderSubmitted (Result Failure SavedOrder)
    | DismissBanner Int
    | CycleTheme
    | ToggleLanguage
    | OpenAuthModal AuthFormMode
    | CloseAuthModal
    | SetAuthMode AuthFormMode
    | SetAuthName String
    | SetAuthEmail String
    | SetAuthPassword String
    | SubmitAuth
    | AuthCompleted (Result Failure AuthUser)
    | CurrentUserLoaded (Result Failure (Maybe AuthUser))
    | LogoutClicked
    | LogoutCompleted (Result Failure ())
    | ToggleOrdersModal
    | CloseOrdersModal
    | OrdersLoaded (Result Failure (List SavedOrder))
    | OpenProfileModal
    | CloseProfileModal
    | SetProfileName String
    | SubmitProfileUpdate
    | ProfileUpdated (Result Failure String)
    | RequestDeleteAccount
    | CancelDeleteAccount
    | ConfirmDeleteAccount
    | AccountDeleted (Result Failure ())
    | EscapePressed
    | CommandFinished (Result Failure ())


type Effect
    = ConnectMarketStream String
    | SendPauseCommand Bool
    | SyncCanvasTheme ThemeMode
    | SyncLanguage Language
    | SyncCanvasFocus String
    | SyncCanvasPeriod ChartPeriod
    | FetchCurrentUser
    | FetchOrders
    | PostOrder { code : String, side : Side, limitPrice : Float, quantity : Int }
    | PostRegister { name : String, email : String, password : String }
    | PostLogin { email : String, password : String }
    | PostLogout
    | PutUserName Int String
    | DeleteUserAccount Int
    | ScheduleBannerDismiss Int


parseThemeMode : String -> ThemeMode
parseThemeMode raw =
    case raw of
        "light" ->
            ThemeLight

        "dark" ->
            ThemeDark

        _ ->
            ThemeSystem


initial : Flags -> ( Model, List Effect )
initial flags =
    let
        theme =
            parseThemeMode flags.themePref

        language =
            Language.parseLanguage flags.languagePref

        model =
            { marketControllable = False
            , sessionNo = 1
            , connected = False
            , viewportWidth = flags.viewportWidth
            , themeMode = theme
            , language = language
            , clock = 36720
            , ticks = 0
            , running = True
            , composite = Stock.indexBase
            , breadthOpen = False
            , breadth = { up = 0, down = 0, flat = Stock.totalIssues }
            , sectors = []
            , stockOrder = []
            , stocks = Dict.empty
            , filter = FilterAll
            , visibleOrder = []
            , gainersCount = 0
            , losersCount = 0
            , selectedCode = "ORBX"
            , mobileDetailOpen = False
            , moreStatsOpen = False
            , chartPeriod = Intraday
            , chartLegend = Nothing
            , dayBounds = Nothing
            , book = Stock.emptyBook
            , bookDepth = 5
            , bookScaleMax = 1
            , tradeSummary = Stock.emptySummary
            , flow = Stock.emptyFlow
            , telemetry = { ms = 0, updates = 0, fps = 60 }
            , ticket = Ticket.initialTicket
            , banner = { visible = False, side = Buy, code = "", quantity = 0, limitPrice = 0, tick = 0.01, seq = 0 }
            , authUser = Nothing
            , authModal =
                { open = False
                , mode = ModeSignIn
                , name = ""
                , email = ""
                , password = ""
                , submitting = False
                , error = Nothing
                }
            , profileModal =
                { open = False
                , name = ""
                , submitting = False
                , confirmDelete = False
                , error = Nothing
                }
            , ordersOpen = False
            , orders = []
            , ordersLoading = True
            }
    in
    ( model
    , [ ConnectMarketStream "ORBX"
      , SyncCanvasTheme theme
      , SyncLanguage language
      , FetchCurrentUser
      , FetchOrders
      ]
    )


isWide : Model -> Bool
isWide model =
    model.viewportWidth >= 700


isSplit : Model -> Bool
isSplit model =
    model.viewportWidth - 380 >= 860


currentStock : Model -> Maybe Stock
currentStock model =
    Dict.get model.selectedCode model.stocks


orderedStocks : Model -> List Stock
orderedStocks model =
    List.filterMap (\c -> Dict.get c model.stocks) model.stockOrder


recomputeFiltered : WatchlistFilter -> List Stock -> { visible : List String, up : Int, down : Int }
recomputeFiltered flt allList =
    let
        counts =
            Filter.countGainersLosers allList

        filtered =
            Filter.filterAndOrderStocks flt allList
    in
    { visible = List.map .code filtered
    , up = counts.up
    , down = counts.down
    }


updateBookScale : Int -> Float -> OrderBook -> Float
updateBookScale depth currentMax book =
    let
        bidSum =
            book.bids |> List.take depth |> List.map .size |> List.sum |> toFloat

        askSum =
            book.asks |> List.take depth |> List.map .size |> List.sum |> toFloat

        target =
            max 1 (max bidSum askSum)
    in
    if currentMax <= 1 || target > currentMax then
        target

    else
        currentMax + (target - currentMax) * 0.05


update : Msg -> Model -> ( Model, List Effect )
update msg model =
    case msg of
        MarketInitialized payload ->
            let
                stockDict =
                    payload.stocks
                        |> List.map (\s -> ( s.code, s ))
                        |> Dict.fromList

                orderList =
                    List.map .code payload.stocks

                filtered =
                    recomputeFiltered model.filter payload.stocks

                scaleMax =
                    updateBookScale model.bookDepth 1 payload.book
            in
            ( { model
                | marketControllable = payload.owner == "user"
                , sessionNo = payload.sessionNo
                , connected = True
                , clock = payload.clock
                , ticks = payload.ticks
                , running = payload.running
                , composite = payload.composite
                , breadth = payload.breadth
                , sectors = payload.sectors
                , stockOrder = orderList
                , stocks = stockDict
                , visibleOrder = filtered.visible
                , gainersCount = filtered.up
                , losersCount = filtered.down
                , selectedCode = payload.focused
                , book = payload.book
                , bookScaleMax = scaleMax
                , flow = payload.flow
              }
            , [ SyncCanvasFocus payload.focused ]
            )

        MarketFrameReceived frame ->
            let
                updatedStocks =
                    List.foldl
                        (\( code, q ) acc ->
                            Dict.update code (Maybe.map (\s -> { s | quote = q })) acc
                        )
                        model.stocks
                        frame.quotes

                nextBook =
                    Maybe.withDefault model.book frame.book

                nextScaleMax =
                    case frame.book of
                        Just b ->
                            updateBookScale model.bookDepth model.bookScaleMax b

                        Nothing ->
                            model.bookScaleMax

                nextTradeSummary =
                    Maybe.withDefault model.tradeSummary frame.tradeSummary

                nextDayBounds =
                    case frame.dayBounds of
                        Just bounds ->
                            Just bounds

                        Nothing ->
                            model.dayBounds

                nextLegend =
                    case frame.chartLegend of
                        Just lg ->
                            Just lg

                        Nothing ->
                            model.chartLegend

                baseModel =
                    { model
                        | clock = frame.clock
                        , ticks = frame.ticks
                        , composite = frame.composite
                        , stocks = updatedStocks
                        , book = nextBook
                        , bookScaleMax = nextScaleMax
                        , tradeSummary = nextTradeSummary
                        , dayBounds = nextDayBounds
                        , chartLegend = nextLegend
                        , telemetry =
                            { ms = model.telemetry.ms
                            , updates = model.telemetry.updates
                            , fps = frame.fps
                            }
                    }
            in
            case frame.pulse of
                Nothing ->
                    ( baseModel, [] )

                Just p ->
                    let
                        allList =
                            orderedStocks baseModel

                        filtered =
                            recomputeFiltered baseModel.filter allList

                        nextFlow =
                            Maybe.withDefault baseModel.flow p.flow
                    in
                    ( { baseModel
                        | breadth = p.breadth
                        , sectors = p.sectors
                        , flow = nextFlow
                        , visibleOrder = filtered.visible
                        , gainersCount = filtered.up
                        , losersCount = filtered.down
                        , telemetry =
                            { ms = p.ms
                            , updates = p.updates
                            , fps = frame.fps
                            }
                      }
                    , []
                    )

        MarketFocusSynced payload ->
            ( { model
                | selectedCode = payload.focused
                , book = payload.book
                , bookScaleMax = updateBookScale model.bookDepth 1 payload.book
                , flow = payload.flow
                , tradeSummary = Stock.emptySummary
              }
            , []
            )

        MarketRunningSynced isRunning ->
            ( { model | running = isRunning }, [] )

        ViewportResized w ->
            ( { model | viewportWidth = w }, [] )

        ToggleBreadth ->
            ( { model | breadthOpen = not model.breadthOpen }, [] )

        ToggleRunning ->
            if model.marketControllable then
                ( model, [ SendPauseCommand (not model.running) ] )

            else
                ( model, [] )

        SelectFilter nextFilter ->
            let
                filtered =
                    recomputeFiltered nextFilter (orderedStocks model)
            in
            ( { model
                | filter = nextFilter
                , visibleOrder = filtered.visible
                , gainersCount = filtered.up
                , losersCount = filtered.down
              }
            , []
            )

        SelectStock code ->
            let
                sameStock =
                    code == model.selectedCode

                mobileOpen =
                    if isWide model then
                        model.mobileDetailOpen

                    else
                        True

                effects =
                    if sameStock then
                        []

                    else
                        [ SyncCanvasFocus code ]
            in
            ( { model
                | selectedCode = code
                , mobileDetailOpen = mobileOpen
                , chartLegend = Nothing
                , dayBounds = Nothing
                , tradeSummary =
                    if sameStock then
                        model.tradeSummary

                    else
                        Stock.emptySummary
              }
            , effects
            )

        CloseMobileDetail ->
            ( { model | mobileDetailOpen = False }, [] )

        ToggleMoreStats ->
            ( { model | moreStatsOpen = not model.moreStatsOpen }, [] )

        SelectChartPeriod period ->
            ( { model | chartPeriod = period, chartLegend = Nothing }
            , [ SyncCanvasPeriod period ]
            )

        ChartLegendUpdated legend ->
            ( { model | chartLegend = Just legend }, [] )

        ToggleBookDepth ->
            let
                nextDepth =
                    if model.bookDepth == 5 then
                        10

                    else
                        5
            in
            ( { model
                | bookDepth = nextDepth
                , bookScaleMax = updateBookScale nextDepth 1 model.book
              }
            , []
            )

        OpenTicket side ->
            let
                initialLimit =
                    currentStock model
                        |> Maybe.map (.quote >> .last)
                        |> Maybe.withDefault 0

                oldTicket =
                    model.ticket
            in
            ( { model
                | ticket =
                    { oldTicket
                        | open = True
                        , side = side
                        , limitPrice = initialLimit
                        , reviewing = False
                        , submitting = False
                        , error = Nothing
                    }
              }
            , []
            )

        CloseTicket ->
            let
                t =
                    model.ticket
            in
            ( { model | ticket = { t | open = False, reviewing = False, error = Nothing } }, [] )

        SetTicketSide side ->
            let
                t =
                    model.ticket
            in
            ( { model | ticket = { t | side = side } }, [] )

        NudgeTicketLimit steps ->
            let
                tick =
                    currentStock model |> Maybe.map .tick |> Maybe.withDefault 0.01

                t =
                    model.ticket
            in
            ( { model | ticket = { t | limitPrice = Ticket.nudgeLimit tick steps t.limitPrice } }, [] )

        UseLastPrice ->
            let
                lastP =
                    currentStock model |> Maybe.map (.quote >> .last) |> Maybe.withDefault model.ticket.limitPrice

                t =
                    model.ticket
            in
            ( { model | ticket = { t | limitPrice = lastP } }, [] )

        SetTicketQuantity qty ->
            let
                t =
                    model.ticket
            in
            ( { model | ticket = { t | quantity = qty } }, [] )

        SetTicketReview reviewing ->
            let
                t =
                    model.ticket
            in
            ( { model | ticket = { t | reviewing = reviewing, error = Nothing } }, [] )

        SubmitOrder ->
            let
                t =
                    model.ticket
            in
            if t.submitting then
                ( model, [] )

            else
                ( { model | ticket = { t | submitting = True, error = Nothing } }
                , [ PostOrder
                        { code = model.selectedCode
                        , side = t.side
                        , limitPrice = t.limitPrice
                        , quantity = t.quantity
                        }
                  ]
                )

        OrderSubmitted (Ok saved) ->
            let
                t =
                    model.ticket

                tick =
                    Dict.get saved.code model.stocks |> Maybe.map .tick |> Maybe.withDefault 0.01

                side =
                    if saved.side == "sell" then
                        Sell

                    else
                        Buy

                nextSeq =
                    model.banner.seq + 1
            in
            ( { model
                | ticket = { t | open = False, reviewing = False, submitting = False, error = Nothing }
                , orders = saved :: model.orders
                , banner =
                    { visible = True
                    , side = side
                    , code = saved.code
                    , quantity = saved.quantity
                    , limitPrice = saved.limitPrice
                    , tick = tick
                    , seq = nextSeq
                    }
              }
            , [ ScheduleBannerDismiss nextSeq ]
            )

        OrderSubmitted (Err errMsg) ->
            let
                t =
                    model.ticket
            in
            ( { model | ticket = { t | submitting = False, error = Just errMsg } }, [] )

        DismissBanner targetSeq ->
            if model.banner.seq == targetSeq then
                let
                    b =
                        model.banner
                in
                ( { model | banner = { b | visible = False } }, [] )

            else
                ( model, [] )

        CycleTheme ->
            let
                nextTheme =
                    Stock.nextThemeMode model.themeMode
            in
            ( { model | themeMode = nextTheme }
            , [ SyncCanvasTheme nextTheme ]
            )

        ToggleLanguage ->
            let
                nextLanguage =
                    Language.toggleLanguage model.language
            in
            ( { model | language = nextLanguage }
            , [ SyncLanguage nextLanguage ]
            )

        OpenAuthModal mode ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | open = True, mode = mode, error = Nothing, password = "" } }, [] )

        CloseAuthModal ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | open = False, error = Nothing, submitting = False } }, [] )

        SetAuthMode mode ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | mode = mode, error = Nothing } }, [] )

        SetAuthName val ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | name = val } }, [] )

        SetAuthEmail val ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | email = val } }, [] )

        SetAuthPassword val ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | password = val } }, [] )

        SubmitAuth ->
            let
                a =
                    model.authModal
            in
            if a.submitting then
                ( model, [] )

            else
                let
                    eff =
                        case a.mode of
                            ModeSignUp ->
                                PostRegister { name = a.name, email = a.email, password = a.password }

                            ModeSignIn ->
                                PostLogin { email = a.email, password = a.password }
                in
                ( { model | authModal = { a | submitting = True, error = Nothing } }, [ eff ] )

        AuthCompleted (Ok user) ->
            let
                a =
                    model.authModal
            in
            ( { model
                | authUser = Just user
                , authModal = { a | open = False, submitting = False, password = "", error = Nothing }
                , ordersLoading = True
              }
            , [ FetchOrders, ConnectMarketStream model.selectedCode ]
            )

        AuthCompleted (Err errMsg) ->
            let
                a =
                    model.authModal
            in
            ( { model | authModal = { a | submitting = False, error = Just errMsg } }, [] )

        CurrentUserLoaded (Ok mUser) ->
            ( { model | authUser = mUser }, [] )

        CurrentUserLoaded (Err _) ->
            ( model, [] )

        LogoutClicked ->
            ( model, [ PostLogout ] )

        LogoutCompleted _ ->
            ( { model | authUser = Nothing, ordersLoading = True }
            , [ FetchOrders, ConnectMarketStream model.selectedCode ]
            )

        ToggleOrdersModal ->
            let
                nextOpen =
                    not model.ordersOpen
            in
            ( { model | ordersOpen = nextOpen, ordersLoading = nextOpen }
            , if nextOpen then
                [ FetchOrders ]

              else
                []
            )

        CloseOrdersModal ->
            ( { model | ordersOpen = False }, [] )

        OrdersLoaded (Ok list) ->
            ( { model | orders = list, ordersLoading = False }, [] )

        OrdersLoaded (Err _) ->
            ( { model | ordersLoading = False }, [] )

        OpenProfileModal ->
            case model.authUser of
                Just user ->
                    ( { model
                        | profileModal =
                            { open = True
                            , name = user.name
                            , submitting = False
                            , confirmDelete = False
                            , error = Nothing
                            }
                      }
                    , []
                    )

                Nothing ->
                    ( model, [] )

        CloseProfileModal ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | open = False, confirmDelete = False, error = Nothing } }, [] )

        SetProfileName val ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | name = val, error = Nothing } }, [] )

        SubmitProfileUpdate ->
            let
                p =
                    model.profileModal

                trimmed =
                    String.trim p.name
            in
            if p.submitting then
                ( model, [] )

            else if String.isEmpty trimmed then
                ( { model | profileModal = { p | error = Just DisplayNameMissing } }, [] )

            else
                case model.authUser of
                    Just user ->
                        ( { model | profileModal = { p | submitting = True, error = Nothing } }
                        , [ PutUserName user.id trimmed ]
                        )

                    Nothing ->
                        ( model, [] )

        ProfileUpdated (Ok updatedName) ->
            let
                p =
                    model.profileModal

                nextUser =
                    Maybe.map (\u -> { u | name = updatedName }) model.authUser
            in
            ( { model
                | authUser = nextUser
                , profileModal = { p | open = False, submitting = False, error = Nothing }
              }
            , []
            )

        ProfileUpdated (Err errMsg) ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | submitting = False, error = Just errMsg } }, [] )

        RequestDeleteAccount ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | confirmDelete = True, error = Nothing } }, [] )

        CancelDeleteAccount ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | confirmDelete = False } }, [] )

        ConfirmDeleteAccount ->
            let
                p =
                    model.profileModal
            in
            if p.submitting then
                ( model, [] )

            else
                case model.authUser of
                    Just user ->
                        ( { model | profileModal = { p | submitting = True, error = Nothing } }
                        , [ DeleteUserAccount user.id ]
                        )

                    Nothing ->
                        ( model, [] )

        AccountDeleted (Ok ()) ->
            let
                p =
                    model.profileModal
            in
            ( { model
                | authUser = Nothing
                , profileModal = { p | open = False, submitting = False, confirmDelete = False, error = Nothing }
                , ordersLoading = True
              }
            , [ PostLogout, FetchOrders ]
            )

        AccountDeleted (Err errMsg) ->
            let
                p =
                    model.profileModal
            in
            ( { model | profileModal = { p | submitting = False, error = Just errMsg } }, [] )

        EscapePressed ->
            let
                t =
                    model.ticket

                a =
                    model.authModal

                p =
                    model.profileModal
            in
            ( { model
                | ticket = { t | open = False, reviewing = False, error = Nothing }
                , authModal = { a | open = False, submitting = False, error = Nothing }
                , profileModal = { p | open = False, confirmDelete = False, error = Nothing }
                , ordersOpen = False
              }
            , []
            )

        CommandFinished _ ->
            ( model, [] )
