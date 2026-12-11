module DomainTest exposing (suite)

import Domain.Filter as Filter exposing (WatchlistFilter(..))
import Domain.Format as Format
import Domain.Stock as Stock exposing (Stock)
import Domain.Ticket as Ticket exposing (Side(..))
import Expect
import Test exposing (Test, describe, test)


sampleStock : String -> Float -> Float -> Float -> Stock
sampleStock code last prevClose turnover =
    { code = code
    , name = code ++ " Corp"
    , sector = "tech"
    , tick = 0.01
    , quote =
        { last = last
        , open = prevClose
        , high = max last prevClose
        , low = min last prevClose
        , prevClose = prevClose
        , volume = 10000
        , turnover = turnover
        , dir = 1
        , changedAt = 1
        }
    }


suite : Test
suite =
    describe "Stocks pure domain"
        [ describe "Domain.Format"
            [ test "formats prices with 2 or 3 decimals based on tick" <|
                \_ ->
                    ( Format.price 0.01 48.2, Format.price 0.005 8.665 )
                        |> Expect.equal ( "48.20", "8.665" )
            , test "formats grouped numbers with commas" <|
                \_ ->
                    Format.grouped 2 4120.55
                        |> Expect.equal "4,120.55"
            , test "formats compact volumes" <|
                \_ ->
                    ( Format.compact 9500, Format.compact 45600, Format.compact 1230000 )
                        |> Expect.equal ( "9500", "45.6K", "1.23M" )
            , test "formats market seconds to HH:MM:SS" <|
                \_ ->
                    ( Format.timeText True 36725, Format.timeText False 34200 )
                        |> Expect.equal ( "10:12:05", "09:30" )
            ]
        , describe "Domain.Filter"
            [ test "filters gainers, losers, and active sorted correctly" <|
                \_ ->
                    let
                        a =
                            sampleStock "AAAA" 105 100 50000

                        b =
                            sampleStock "BBBB" 90 100 90000

                        c =
                            sampleStock "CCCC" 110 100 10000

                        all =
                            [ a, b, c ]
                    in
                    { gainers = Filter.filterAndOrderStocks FilterGainers all |> List.map .code
                    , losers = Filter.filterAndOrderStocks FilterLosers all |> List.map .code
                    , active = Filter.filterAndOrderStocks FilterActive all |> List.map .code
                    , counts = Filter.countGainersLosers all
                    }
                        |> Expect.equal
                            { gainers = [ "CCCC", "AAAA" ]
                            , losers = [ "BBBB" ]
                            , active = [ "BBBB", "AAAA", "CCCC" ]
                            , counts = { up = 2, down = 1 }
                            }
            ]
        , describe "Domain.Ticket"
            [ test "computes fee floor, buy total, sell total, and limit nudge" <|
                \_ ->
                    let
                        buyTicket =
                            { open = True
                            , side = Buy
                            , limitPrice = 50
                            , quantity = 500
                            , reviewing = True
                            , submitting = False
                            , error = Nothing
                            }

                        sellTicket =
                            { buyTicket | side = Sell, limitPrice = 10, quantity = 100 }
                    in
                    { buyCost = Format.fixed 2 (Ticket.estimatedCost buyTicket)
                    , buyFee = Format.fixed 2 (Ticket.estimatedFee buyTicket)
                    , buyTotal = Format.fixed 2 (Ticket.estimatedTotal buyTicket)
                    , sellFee = Format.fixed 2 (Ticket.estimatedFee sellTicket)
                    , sellTotal = Format.fixed 2 (Ticket.estimatedTotal sellTicket)
                    , nudged = Format.price 0.01 (Ticket.nudgeLimit 0.01 1 48.2)
                    }
                        |> Expect.equal
                            { buyCost = "25000.00"
                            , buyFee = "7.50"
                            , buyTotal = "25007.50"
                            , sellFee = "1.00"
                            , sellTotal = "999.00"
                            , nudged = "48.21"
                            }
            ]
        ]
