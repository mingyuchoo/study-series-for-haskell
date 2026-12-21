module Domain.Failure exposing (Failure(..))


type Failure
    = RequestTimedOut
    | NetworkUnavailable
    | InvalidUrl String
    | UnexpectedStatus Int
    | UnreadableResponse String
    | RejectedByServer String
    | DisplayNameMissing
