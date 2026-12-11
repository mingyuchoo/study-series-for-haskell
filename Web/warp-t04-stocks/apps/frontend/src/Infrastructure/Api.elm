module Infrastructure.Api exposing
    ( deleteUserAccount
    , fetchCurrentUser
    , fetchOrders
    , postFocus
    , postLogin
    , postLogout
    , postOrder
    , postPause
    , postRegister
    , putUserName
    )

import Application.Stocks as Stocks exposing (Msg(..))
import Domain.Stock exposing (AuthUser, SavedOrder)
import Domain.Ticket as Ticket exposing (Side)
import Http
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode


fetchCurrentUser : Cmd Msg
fetchCurrentUser =
    Http.request
        { method = "GET"
        , headers = []
        , url = "/api/auth/me"
        , body = Http.emptyBody
        , expect = expectOptionalUser CurrentUserLoaded
        , timeout = Just 10000
        , tracker = Nothing
        }


fetchOrders : Cmd Msg
fetchOrders =
    Http.get
        { url = "/api/orders"
        , expect = expectJsonWithError OrdersLoaded (Decode.list savedOrderDecoder)
        }


postOrder : { code : String, side : Side, limitPrice : Float, quantity : Int } -> Cmd Msg
postOrder req =
    Http.post
        { url = "/api/orders"
        , body =
            Http.jsonBody
                (Encode.object
                    [ ( "code", Encode.string req.code )
                    , ( "side", Encode.string (Ticket.sideId req.side) )
                    , ( "limitPrice", Encode.float req.limitPrice )
                    , ( "quantity", Encode.int req.quantity )
                    ]
                )
        , expect = expectJsonWithError OrderSubmitted savedOrderDecoder
        }


postRegister : { name : String, email : String, password : String } -> Cmd Msg
postRegister req =
    Http.post
        { url = "/api/auth/register"
        , body =
            Http.jsonBody
                (Encode.object
                    [ ( "name", Encode.string req.name )
                    , ( "email", Encode.string req.email )
                    , ( "password", Encode.string req.password )
                    ]
                )
        , expect = expectJsonWithError AuthCompleted authUserResponseDecoder
        }


postLogin : { email : String, password : String } -> Cmd Msg
postLogin req =
    Http.post
        { url = "/api/auth/login"
        , body =
            Http.jsonBody
                (Encode.object
                    [ ( "email", Encode.string req.email )
                    , ( "password", Encode.string req.password )
                    ]
                )
        , expect = expectJsonWithError AuthCompleted authUserResponseDecoder
        }


postLogout : Cmd Msg
postLogout =
    Http.post
        { url = "/api/auth/logout"
        , body = Http.emptyBody
        , expect = expectEmpty LogoutCompleted
        }


putUserName : Int -> String -> Cmd Msg
putUserName uid newName =
    Http.request
        { method = "PUT"
        , headers = []
        , url = "/api/users/" ++ String.fromInt uid
        , body = Http.jsonBody (Encode.object [ ( "name", Encode.string newName ) ])
        , expect = expectJsonWithError ProfileUpdated (Decode.field "name" Decode.string)
        , timeout = Just 10000
        , tracker = Nothing
        }


deleteUserAccount : Int -> Cmd Msg
deleteUserAccount uid =
    Http.request
        { method = "DELETE"
        , headers = []
        , url = "/api/users/" ++ String.fromInt uid
        , body = Http.emptyBody
        , expect = expectEmpty AccountDeleted
        , timeout = Just 10000
        , tracker = Nothing
        }


postFocus : String -> String -> Cmd Msg
postFocus sessionId code =
    Http.post
        { url = "/api/market/focus"
        , body =
            Http.jsonBody
                (Encode.object
                    [ ( "sessionId", Encode.string sessionId )
                    , ( "code", Encode.string code )
                    ]
                )
        , expect = expectEmpty CommandFinished
        }


postPause : String -> Bool -> Cmd Msg
postPause sessionId shouldRun =
    let
        endpoint =
            if shouldRun then
                "/api/market/resume"

            else
                "/api/market/pause"
    in
    Http.post
        { url = endpoint
        , body =
            Http.jsonBody
                (Encode.object
                    [ ( "sessionId", Encode.string sessionId ) ]
                )
        , expect = expectEmpty CommandFinished
        }


authUserResponseDecoder : Decoder AuthUser
authUserResponseDecoder =
    Decode.field "user" authUserDecoder


authUserDecoder : Decoder AuthUser
authUserDecoder =
    Decode.map3 AuthUser
        (Decode.field "id" Decode.int)
        (Decode.field "name" Decode.string)
        (Decode.field "email" Decode.string)


savedOrderDecoder : Decoder SavedOrder
savedOrderDecoder =
    Decode.succeed SavedOrder
        |> andMap (Decode.field "id" Decode.int)
        |> andMap (Decode.field "code" Decode.string)
        |> andMap (Decode.field "side" Decode.string)
        |> andMap (Decode.field "limitPrice" Decode.float)
        |> andMap (Decode.field "quantity" Decode.int)
        |> andMap (Decode.field "estimatedCost" Decode.float)
        |> andMap (Decode.field "fee" Decode.float)
        |> andMap (Decode.field "totalAmount" Decode.float)
        |> andMap (Decode.field "status" Decode.string)
        |> andMap (Decode.field "createdAt" Decode.string)


andMap : Decoder a -> Decoder (a -> b) -> Decoder b
andMap =
    Decode.map2 (|>)


expectOptionalUser : (Result String (Maybe AuthUser) -> msg) -> Http.Expect msg
expectOptionalUser toMsg =
    Http.expectStringResponse toMsg <|
        \response ->
            case response of
                Http.BadUrl_ url ->
                    Err ("Invalid URL: " ++ url)

                Http.Timeout_ ->
                    Err "Request timed out."

                Http.NetworkError_ ->
                    Err "Network error."

                Http.BadStatus_ meta _ ->
                    if meta.statusCode == 401 then
                        Ok Nothing

                    else
                        Err ("HTTP " ++ String.fromInt meta.statusCode)

                Http.GoodStatus_ _ body ->
                    case Decode.decodeString authUserResponseDecoder body of
                        Ok user ->
                            Ok (Just user)

                        Err _ ->
                            Ok Nothing


expectJsonWithError : (Result String a -> msg) -> Decoder a -> Http.Expect msg
expectJsonWithError toMsg decoder =
    Http.expectStringResponse toMsg <|
        \response ->
            case response of
                Http.BadUrl_ url ->
                    Err ("Invalid URL: " ++ url)

                Http.Timeout_ ->
                    Err "Request timed out."

                Http.NetworkError_ ->
                    Err "Network error."

                Http.BadStatus_ meta body ->
                    case Decode.decodeString (Decode.field "error" Decode.string) body of
                        Ok serverError ->
                            Err serverError

                        Err _ ->
                            Err ("Request failed (" ++ String.fromInt meta.statusCode ++ ").")

                Http.GoodStatus_ _ body ->
                    case Decode.decodeString decoder body of
                        Ok value ->
                            Ok value

                        Err err ->
                            Err (Decode.errorToString err)


expectEmpty : (Result String () -> msg) -> Http.Expect msg
expectEmpty toMsg =
    Http.expectStringResponse toMsg <|
        \response ->
            case response of
                Http.GoodStatus_ _ _ ->
                    Ok ()

                Http.BadStatus_ meta _ ->
                    Err ("HTTP " ++ String.fromInt meta.statusCode)

                Http.Timeout_ ->
                    Err "Request timed out."

                Http.NetworkError_ ->
                    Err "Network error."

                Http.BadUrl_ url ->
                    Err ("Invalid URL: " ++ url)
