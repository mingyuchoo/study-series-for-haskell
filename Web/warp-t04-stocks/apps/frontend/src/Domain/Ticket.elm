module Domain.Ticket exposing
    ( Side(..)
    , TicketState
    , buyingPower
    , buyingPowerPercent
    , estimatedCost
    , estimatedFee
    , estimatedTotal
    , initialTicket
    , nudgeLimit
    , quantities
    , sideId
    , sideVerb
    )


type Side
    = Buy
    | Sell


sideId : Side -> String
sideId side =
    case side of
        Buy ->
            "buy"

        Sell ->
            "sell"


sideVerb : Side -> String
sideVerb side =
    case side of
        Buy ->
            "Buy"

        Sell ->
            "Sell"


buyingPower : Float
buyingPower =
    250000


quantities : List Int
quantities =
    [ 100, 500, 1000, 5000 ]


type alias TicketState =
    { open : Bool
    , side : Side
    , limitPrice : Float
    , quantity : Int
    , reviewing : Bool
    , submitting : Bool
    , error : Maybe String
    }


initialTicket : TicketState
initialTicket =
    { open = False
    , side = Buy
    , limitPrice = 0
    , quantity = 500
    , reviewing = False
    , submitting = False
    , error = Nothing
    }


estimatedCost : TicketState -> Float
estimatedCost t =
    t.limitPrice * toFloat t.quantity


estimatedFee : TicketState -> Float
estimatedFee t =
    max 1 (estimatedCost t * 0.0003)


estimatedTotal : TicketState -> Float
estimatedTotal t =
    let
        cost =
            estimatedCost t

        fee =
            estimatedFee t
    in
    case t.side of
        Buy ->
            cost + fee

        Sell ->
            max 0 (cost - fee)


buyingPowerPercent : TicketState -> Float
buyingPowerPercent t =
    (estimatedCost t / buyingPower) * 100


nudgeLimit : Float -> Int -> Float -> Float
nudgeLimit tick steps current =
    let
        stepCount =
            round (current / tick) + steps
    in
    max tick (toFloat stepCount * tick)
