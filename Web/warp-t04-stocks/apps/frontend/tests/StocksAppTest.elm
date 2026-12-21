module StocksAppTest exposing (suite)

import Application.Stocks as Stocks exposing (AuthFormMode(..), Effect(..), Msg(..))
import Domain.Failure exposing (Failure(..))
import Domain.Filter exposing (WatchlistFilter(..))
import Domain.Language exposing (Language(..))
import Domain.Stock as Stock exposing (ChartPeriod(..), ThemeMode(..))
import Domain.Ticket exposing (Side(..))
import Expect
import Test exposing (Test, describe, test)


bootModel : Stocks.Model
bootModel =
    Stocks.initial { viewportWidth = 1440, themePref = "system", languagePref = "en" }
        |> Tuple.first


marketOwnedBy : String -> Stocks.Model
marketOwnedBy owner =
    Stocks.update
        (MarketInitialized
            { owner = owner
            , sessionNo = 3
            , clock = 36720
            , ticks = 10
            , running = True
            , composite = Stock.indexBase
            , focused = "ORBX"
            , breadth = { up = 0, down = 0, flat = 0 }
            , sectors = []
            , book = Stock.emptyBook
            , flow = Stock.emptyFlow
            , stocks = []
            }
        )
        bootModel
        |> Tuple.first


suite : Test
suite =
    describe "Application.Stocks update"
        [ test "initial emits stream connect, theme sync, language sync, user fetch, and orders fetch" <|
            \_ ->
                let
                    ( model, effects ) =
                        Stocks.initial { viewportWidth = 1440, themePref = "dark", languagePref = "ko" }
                in
                ( model.themeMode, model.language, effects )
                    |> Expect.equal
                        ( ThemeDark
                        , Korean
                        , [ ConnectMarketStream "ORBX"
                          , SyncCanvasTheme ThemeDark
                          , SyncLanguage Korean
                          , FetchCurrentUser
                          , FetchOrders
                          ]
                        )
        , test "toggles language English -> Korean -> English and syncs each change" <|
            \_ ->
                let
                    ( m1, e1 ) =
                        Stocks.update ToggleLanguage bootModel

                    ( m2, e2 ) =
                        Stocks.update ToggleLanguage m1
                in
                ( ( bootModel.language, m1.language, m2.language ), e1, e2 )
                    |> Expect.equal
                        ( ( English, Korean, English )
                        , [ SyncLanguage Korean ]
                        , [ SyncLanguage English ]
                        )
        , test "rejects an empty display name with a typed failure" <|
            \_ ->
                let
                    ( authed, _ ) =
                        Stocks.update (AuthCompleted (Ok { id = 7, name = "Ada", email = "ada@example.com" })) bootModel

                    ( opened, _ ) =
                        Stocks.update OpenProfileModal authed

                    ( blanked, _ ) =
                        Stocks.update (SetProfileName "   ") opened

                    ( rejected, effects ) =
                        Stocks.update SubmitProfileUpdate blanked
                in
                ( rejected.profileModal.error, effects )
                    |> Expect.equal ( Just DisplayNameMissing, [] )
        , test "cycles theme System -> Light -> Dark -> System" <|
            \_ ->
                let
                    ( m1, e1 ) =
                        Stocks.update CycleTheme bootModel

                    ( m2, _ ) =
                        Stocks.update CycleTheme m1

                    ( m3, _ ) =
                        Stocks.update CycleTheme m2
                in
                { first = m1.themeMode
                , second = m2.themeMode
                , third = m3.themeMode
                , effects = e1
                }
                    |> Expect.equal
                        { first = ThemeLight
                        , second = ThemeDark
                        , third = ThemeSystem
                        , effects = [ SyncCanvasTheme ThemeLight ]
                        }
        , test "toggles breadth, book depth 5 <-> 10, and chart period" <|
            \_ ->
                let
                    ( m1, _ ) =
                        Stocks.update ToggleBreadth bootModel

                    ( m2, _ ) =
                        Stocks.update ToggleBookDepth m1

                    ( m3, e3 ) =
                        Stocks.update (SelectChartPeriod Daily1D) m2
                in
                { breadthOpen = m1.breadthOpen
                , depth = m2.bookDepth
                , period = m3.chartPeriod
                , effects = e3
                }
                    |> Expect.equal
                        { breadthOpen = True
                        , depth = 10
                        , period = Daily1D
                        , effects = [ SyncCanvasPeriod Daily1D ]
                        }
        , test "handles order ticket open, review, and submit effect" <|
            \_ ->
                let
                    ( m1, _ ) =
                        Stocks.update (OpenTicket Sell) bootModel

                    ( m2, _ ) =
                        Stocks.update (SetTicketQuantity 1000) m1

                    ( m3, _ ) =
                        Stocks.update (SetTicketReview True) m2

                    ( m4, effects ) =
                        Stocks.update SubmitOrder m3
                in
                { side = m4.ticket.side
                , qty = m4.ticket.quantity
                , submitting = m4.ticket.submitting
                , effectCount = List.length effects
                }
                    |> Expect.equal
                        { side = Sell
                        , qty = 1000
                        , submitting = True
                        , effectCount = 1
                        }
        , test "handles auth modal sign up mode and submission" <|
            \_ ->
                let
                    ( m1, _ ) =
                        Stocks.update (OpenAuthModal ModeSignUp) bootModel

                    ( m2, _ ) =
                        Stocks.update (SetAuthName "Ada") m1

                    ( m3, _ ) =
                        Stocks.update (SetAuthEmail "ada@example.com") m2

                    ( m4, _ ) =
                        Stocks.update (SetAuthPassword "secret123") m3

                    ( m5, effects ) =
                        Stocks.update SubmitAuth m4
                in
                ( m5.authModal.open, m5.authModal.submitting, effects )
                    |> Expect.equal
                        ( True
                        , True
                        , [ PostRegister { name = "Ada", email = "ada@example.com", password = "secret123" } ]
                        )
        , test "selects filter and switches mobile detail visibility on narrow viewports" <|
            \_ ->
                let
                    narrow =
                        Stocks.initial { viewportWidth = 390, themePref = "system", languagePref = "en" } |> Tuple.first

                    ( m1, _ ) =
                        Stocks.update (SelectFilter FilterGainers) narrow

                    ( m2, _ ) =
                        Stocks.update (SelectStock "NVSM") m1

                    ( m3, _ ) =
                        Stocks.update CloseMobileDetail m2
                in
                ( m1.filter, m2.mobileDetailOpen, m3.mobileDetailOpen )
                    |> Expect.equal ( FilterGainers, True, False )
        , test "lets only the market owner pause, and waits for the server to confirm" <|
            \_ ->
                let
                    guest =
                        marketOwnedBy "guest"

                    owner =
                        marketOwnedBy "user"

                    ( guestAfter, guestEffects ) =
                        Stocks.update ToggleRunning guest

                    ( ownerAfter, ownerEffects ) =
                        Stocks.update ToggleRunning owner

                    ( confirmed, _ ) =
                        Stocks.update (MarketRunningSynced False) ownerAfter
                in
                { guest = ( guest.marketControllable, guestAfter.running, guestEffects )
                , owner = ( owner.marketControllable, ownerAfter.running, ownerEffects )
                , confirmed = confirmed.running
                , sessionNo = owner.sessionNo
                }
                    |> Expect.equal
                        { guest = ( False, True, [] )
                        , owner = ( True, True, [ SendPauseCommand False ] )
                        , confirmed = False
                        , sessionNo = 3
                        }
        , test "reconnects the market stream after sign-in and sign-out" <|
            \_ ->
                let
                    ( _, signInEffects ) =
                        Stocks.update (AuthCompleted (Ok { id = 7, name = "Ada", email = "ada@example.com" })) bootModel

                    ( _, signOutEffects ) =
                        Stocks.update (LogoutCompleted (Ok ())) bootModel
                in
                ( List.member (ConnectMarketStream "ORBX") signInEffects
                , List.member (ConnectMarketStream "ORBX") signOutEffects
                )
                    |> Expect.equal ( True, True )
        , test "leaves stream focus to the canvas layer when a stock is selected" <|
            \_ ->
                Stocks.update (SelectStock "NVSM") bootModel
                    |> Tuple.second
                    |> Expect.equal [ SyncCanvasFocus "NVSM" ]
        , test "closes open modals on EscapePressed and handles profile update and account deletion" <|
            \_ ->
                let
                    ( authed, _ ) =
                        Stocks.update (AuthCompleted (Ok { id = 7, name = "Ada", email = "ada@example.com" })) bootModel

                    ( mOpen, _ ) =
                        Stocks.update OpenProfileModal authed

                    ( mEsc, _ ) =
                        Stocks.update EscapePressed mOpen

                    ( mReopen, _ ) =
                        Stocks.update OpenProfileModal mEsc

                    ( mRenamed, _ ) =
                        Stocks.update (SetProfileName "Ada Lovelace") mReopen

                    ( _, saveEffs ) =
                        Stocks.update SubmitProfileUpdate mRenamed

                    ( mConfirm, _ ) =
                        Stocks.update RequestDeleteAccount mRenamed

                    ( _, delEffs ) =
                        Stocks.update ConfirmDeleteAccount mConfirm
                in
                { closedOnEsc = not mEsc.profileModal.open
                , saveEffs = saveEffs
                , delEffs = delEffs
                }
                    |> Expect.equal
                        { closedOnEsc = True
                        , saveEffs = [ PutUserName 7 "Ada Lovelace" ]
                        , delEffs = [ DeleteUserAccount 7 ]
                        }
        ]
