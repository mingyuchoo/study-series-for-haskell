module Domain.Format exposing
    ( compact
    , fixed
    , grouped
    , percent
    , price
    , signed
    , timeText
    , toneClass
    )


price : Float -> Float -> String
price tick value =
    if tick < 0.01 then
        fixed 3 value

    else
        fixed 2 value


fixed : Int -> Float -> String
fixed decimals value =
    let
        isNeg =
            value < 0

        absVal =
            abs value

        factor =
            10 ^ decimals

        scaled =
            round (absVal * toFloat factor)

        whole =
            scaled // factor

        frac =
            modBy factor scaled

        signStr =
            if isNeg && scaled > 0 then
                "-"

            else
                ""
    in
    if decimals <= 0 then
        signStr ++ String.fromInt whole

    else
        signStr ++ String.fromInt whole ++ "." ++ String.padLeft decimals '0' (String.fromInt frac)


grouped : Int -> Float -> String
grouped decimals value =
    let
        isNeg =
            value < 0

        raw =
            fixed decimals (abs value)

        ( wholePart, fracPart ) =
            case String.split "." raw of
                [ w, f ] ->
                    ( w, "." ++ f )

                [ w ] ->
                    ( w, "" )

                _ ->
                    ( raw, "" )

        commas =
            insertCommas wholePart
    in
    (if isNeg && value /= 0 then
        "-"

     else
        ""
    )
        ++ commas
        ++ fracPart


insertCommas : String -> String
insertCommas digits =
    digits
        |> String.reverse
        |> chunkBy3
        |> String.join ","
        |> String.reverse


chunkBy3 : String -> List String
chunkBy3 str =
    if String.length str <= 3 then
        [ str ]

    else
        String.left 3 str :: chunkBy3 (String.dropLeft 3 str)


compact : Float -> String
compact value =
    let
        a =
            abs value
    in
    if a >= 1.0e9 then
        fixed 2 (value / 1.0e9) ++ "B"

    else if a >= 1.0e6 then
        fixed 2 (value / 1.0e6) ++ "M"

    else if a >= 1.0e4 then
        fixed 1 (value / 1.0e3) ++ "K"

    else
        String.fromInt (round value)


signed : Int -> Float -> String
signed decimals value =
    let
        prefix =
            if value >= 0 then
                "+"

            else
                ""
    in
    prefix ++ fixed decimals value


percent : Float -> Float -> Float
percent last prevClose =
    if prevClose == 0 then
        0

    else
        ((last - prevClose) / prevClose) * 100


timeText : Bool -> Int -> String
timeText withSeconds totalSeconds =
    let
        hours =
            totalSeconds // 3600

        minutes =
            modBy 3600 totalSeconds // 60

        secs =
            modBy 60 totalSeconds

        hm =
            pad2 hours ++ ":" ++ pad2 minutes
    in
    if withSeconds then
        hm ++ ":" ++ pad2 secs

    else
        hm


pad2 : Int -> String
pad2 n =
    String.padLeft 2 '0' (String.fromInt n)


toneClass : Float -> String
toneClass value =
    if value > 0 then
        "tone-up"

    else if value < 0 then
        "tone-down"

    else
        "tone-muted"
