module Presentation.Modals exposing (viewAuthModal, viewBanner, viewOrdersModal, viewProfileModal, viewTicketModal)

import Application.Stocks as Stocks exposing (AuthFormMode(..), AuthModalState, BannerState, Model, Msg(..), ProfileModalState)
import Domain.Format as Format
import Domain.Stock exposing (AuthUser, SavedOrder, Stock)
import Domain.Ticket as Ticket exposing (Side(..), TicketState)
import Html exposing (Html, button, div, form, input, label, span, text)
import Html.Attributes exposing (attribute, class, disabled, placeholder, style, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit, stopPropagationOn)
import Json.Decode as Decode


stopClick : Html.Attribute Msg
stopClick =
    stopPropagationOn "click" (Decode.succeed ( CommandFinished (Ok ()), True ))


viewBanner : BannerState -> Html Msg
viewBanner banner =
    div
        [ class
            (if banner.visible then
                "toast-banner is-visible"

             else
                "toast-banner"
            )
        , attribute "role" "status"
        , attribute "aria-live" "polite"
        ]
        [ div
            [ class
                (if banner.side == Buy then
                    "toast-badge is-up"

                 else
                    "toast-badge is-down"
                )
            ]
            [ span [ class "icon icon-check" ] [] ]
        , div [ class "toast-body" ]
            [ div [ class "toast-title" ] [ text banner.title ]
            , div [ class "toast-detail tabular" ] [ text banner.detail ]
            ]
        ]


viewTicketModal : Stock -> TicketState -> Bool -> Html Msg
viewTicketModal stock ticket wide =
    if not ticket.open then
        text ""

    else
        let
            verb =
                Ticket.sideVerb ticket.side

            cost =
                Ticket.estimatedCost ticket

            fee =
                Ticket.estimatedFee ticket

            total =
                Ticket.estimatedTotal ticket

            powerPct =
                Ticket.buyingPowerPercent ticket

            barWidth =
                min 100 powerPct

            barTone =
                if cost > Ticket.buyingPower then
                    "is-danger"

                else if ticket.side == Buy then
                    "is-up"

                else
                    "is-down"
        in
        div
            [ class
                (if wide then
                    "modal-backdrop"

                 else
                    "modal-backdrop is-sheet"
                )
            , onClick CloseTicket
            ]
            [ div
                [ class
                    (if wide then
                        "modal-card ticket-card"

                     else
                        "sheet-card ticket-card"
                    )
                , stopClick
                ]
                [ div [ class "ticket-head" ]
                    [ span [ class "ticket-title" ] [ text (verb ++ " " ++ stock.code) ]
                    , span [ class "ticket-sub tabular" ] [ text "simulated · saved in SQLite" ]
                    ]
                , div [ class "segmented" ]
                    [ sideTab ticket.side Buy "Buy"
                    , sideTab ticket.side Sell "Sell"
                    ]
                , div [ class "ticket-group" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ] [ text "Limit price" ]
                        , button
                            [ type_ "button"
                            , class "ticket-link tabular"
                            , onClick UseLastPrice
                            ]
                            [ text ("use last " ++ Format.price stock.tick stock.quote.last) ]
                        ]
                    , div [ class "stepper-row" ]
                        [ button
                            [ type_ "button"
                            , class "stepper-btn"
                            , attribute "aria-label" "Lower the price"
                            , onClick (NudgeTicketLimit -1)
                            ]
                            [ span [ class "icon icon-minus" ] [] ]
                        , div [ class "stepper-val tabular" ]
                            [ text (Format.price stock.tick ticket.limitPrice) ]
                        , button
                            [ type_ "button"
                            , class "stepper-btn"
                            , attribute "aria-label" "Raise the price"
                            , onClick (NudgeTicketLimit 1)
                            ]
                            [ span [ class "icon icon-plus" ] [] ]
                        ]
                    ]
                , div [ class "ticket-group" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ] [ text "Quantity" ]
                        , span [ class "ticket-sub tabular" ]
                            [ text (Format.grouped 0 (toFloat ticket.quantity) ++ " sh") ]
                        ]
                    , div [ class "qty-chips" ]
                        (List.map (qtyChip ticket.quantity) Ticket.quantities)
                    ]
                , div [ class "ticket-estimate" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ]
                            [ text
                                ("Estimated "
                                    ++ (if ticket.side == Buy then
                                            "cost"

                                        else
                                            "proceeds"
                                       )
                                )
                            ]
                        , span [ class "ticket-cost tabular" ] [ text (Format.grouped 2 cost) ]
                        ]
                    , div [ class "power-track" ]
                        [ div
                            [ class ("power-fill " ++ barTone)
                            , style "width" (Format.fixed 1 barWidth ++ "%")
                            ]
                            []
                        ]
                    , div [ class "ticket-sub tabular" ]
                        [ text
                            (Format.fixed 1 powerPct
                                ++ "% of "
                                ++ Format.grouped 0 Ticket.buyingPower
                                ++ " buying power"
                            )
                        ]
                    ]
                , case ticket.error of
                    Just err ->
                        div [ class "form-error" ] [ text err ]

                    Nothing ->
                        text ""
                , if ticket.reviewing then
                    div
                        [ class
                            (if ticket.side == Buy then
                                "review-box is-up"

                             else
                                "review-box is-down"
                            )
                        ]
                        [ div [ class "review-head" ]
                            [ span
                                [ class
                                    (if ticket.side == Buy then
                                        "review-title tone-up"

                                     else
                                        "review-title tone-down"
                                    )
                                ]
                                [ text (verb ++ " " ++ Format.grouped 0 (toFloat ticket.quantity) ++ " " ++ stock.code) ]
                            , span [ class "review-tag tabular" ] [ text "LIMIT · DAY" ]
                            ]
                        , div [ class "review-lines" ]
                            [ reviewLine "Limit" (Format.price stock.tick ticket.limitPrice) False
                            , reviewLine "Fees (est.)" (Format.grouped 2 fee) False
                            , reviewLine "Total" (Format.grouped 2 total) True
                            ]
                        , div [ class "review-actions" ]
                            [ button
                                [ type_ "button"
                                , class "btn btn-secondary"
                                , disabled ticket.submitting
                                , onClick (SetTicketReview False)
                                ]
                                [ text "Edit" ]
                            , button
                                [ type_ "button"
                                , class "btn btn-primary btn-grow"
                                , disabled ticket.submitting
                                , onClick SubmitOrder
                                ]
                                [ text
                                    (if ticket.submitting then
                                        "Placing..."

                                     else
                                        "Place " ++ String.toLower verb ++ " order"
                                    )
                                ]
                            ]
                        ]

                  else
                    button
                        [ type_ "button"
                        , class "btn btn-primary btn-full"
                        , onClick (SetTicketReview True)
                        ]
                        [ text ("Review " ++ String.toLower verb) ]
                ]
            ]


sideTab : Side -> Side -> String -> Html Msg
sideTab current target labelText =
    button
        [ type_ "button"
        , class
            (if current == target then
                "segmented-item is-active"

             else
                "segmented-item"
            )
        , onClick (SetTicketSide target)
        ]
        [ text labelText ]


qtyChip : Int -> Int -> Html Msg
qtyChip current q =
    let
        lbl =
            if q >= 1000 then
                String.fromInt (q // 1000) ++ "K"

            else
                String.fromInt q
    in
    button
        [ type_ "button"
        , class
            (if current == q then
                "qty-chip is-selected tabular"

             else
                "qty-chip tabular"
            )
        , onClick (SetTicketQuantity q)
        ]
        [ text lbl ]


reviewLine : String -> String -> Bool -> Html Msg
reviewLine lbl val isStrong =
    div [ class "review-line" ]
        [ span [ class "review-label" ] [ text lbl ]
        , span
            [ class
                (if isStrong then
                    "review-val is-strong tabular"

                 else
                    "review-val tabular"
                )
            ]
            [ text val ]
        ]


viewAuthModal : AuthModalState -> Html Msg
viewAuthModal auth =
    if not auth.open then
        text ""

    else
        let
            isSignUp =
                auth.mode == ModeSignUp
        in
        div [ class "modal-backdrop", onClick CloseAuthModal ]
            [ form
                [ class "modal-card auth-card"
                , stopClick
                , onSubmit SubmitAuth
                ]
                [ div [ class "ticket-head" ]
                    [ span [ class "ticket-title" ]
                        [ text
                            (if isSignUp then
                                "Create account"

                             else
                                "Sign in"
                            )
                        ]
                    , button
                        [ type_ "button"
                        , class "icon-pill"
                        , attribute "aria-label" "Close"
                        , onClick CloseAuthModal
                        ]
                        [ span [ class "icon icon-close" ] [] ]
                    ]
                , div [ class "segmented" ]
                    [ button
                        [ type_ "button"
                        , class
                            (if not isSignUp then
                                "segmented-item is-active"

                             else
                                "segmented-item"
                            )
                        , onClick (SetAuthMode ModeSignIn)
                        ]
                        [ text "Sign in" ]
                    , button
                        [ type_ "button"
                        , class
                            (if isSignUp then
                                "segmented-item is-active"

                             else
                                "segmented-item"
                            )
                        , onClick (SetAuthMode ModeSignUp)
                        ]
                        [ text "Sign up" ]
                    ]
                , if isSignUp then
                    div [ class "form-field" ]
                        [ label [ class "ticket-label" ] [ text "Full name" ]
                        , input
                            [ type_ "text"
                            , class "text-input"
                            , placeholder "Alex Kim"
                            , value auth.name
                            , onInput SetAuthName
                            ]
                            []
                        ]

                  else
                    text ""
                , div [ class "form-field" ]
                    [ label [ class "ticket-label" ] [ text "Email" ]
                    , input
                        [ type_ "email"
                        , class "text-input"
                        , placeholder "alex@example.com"
                        , value auth.email
                        , onInput SetAuthEmail
                        ]
                        []
                    ]
                , div [ class "form-field" ]
                    [ label [ class "ticket-label" ] [ text "Password" ]
                    , input
                        [ type_ "password"
                        , class "text-input"
                        , placeholder "At least 6 characters"
                        , value auth.password
                        , onInput SetAuthPassword
                        ]
                        []
                    ]
                , case auth.error of
                    Just err ->
                        div [ class "form-error" ] [ text err ]

                    Nothing ->
                        text ""
                , button
                    [ type_ "submit"
                    , class "btn btn-primary btn-full"
                    , disabled auth.submitting
                    ]
                    [ text
                        (if auth.submitting then
                            "Submitting..."

                         else if isSignUp then
                            "Create account"

                         else
                            "Sign in"
                        )
                    ]
                ]
            ]


viewOrdersModal : Model -> Html Msg
viewOrdersModal model =
    if not model.ordersOpen then
        text ""

    else
        div [ class "modal-backdrop", onClick CloseOrdersModal ]
            [ div [ class "modal-card orders-card", stopClick ]
                [ div [ class "ticket-head" ]
                    [ div []
                        [ div [ class "ticket-title" ] [ text "Saved orders" ]
                        , div [ class "ticket-sub" ]
                            [ text
                                (case model.authUser of
                                    Just u ->
                                        u.name ++ " (" ++ u.email ++ ") · SQLite"

                                    Nothing ->
                                        "Guest session · SQLite"
                                )
                            ]
                        ]
                    , button
                        [ type_ "button"
                        , class "icon-pill"
                        , attribute "aria-label" "Close orders"
                        , onClick CloseOrdersModal
                        ]
                        [ span [ class "icon icon-close" ] [] ]
                    ]
                , if model.ordersLoading then
                    div [ class "watchlist-empty" ] [ text "Loading saved orders..." ]

                  else if List.isEmpty model.orders then
                    div [ class "watchlist-empty" ] [ text "No simulated orders saved yet." ]

                  else
                    div [ class "orders-list" ] (List.map viewOrderRow model.orders)
                ]
            ]


viewOrderRow : SavedOrder -> Html Msg
viewOrderRow ord =
    let
        isBuy =
            ord.side == "buy"

        sideClass =
            if isBuy then
                "order-side-pill is-up"

            else
                "order-side-pill is-down"
    in
    div [ class "saved-order-row tabular" ]
        [ div [ class "saved-order-top" ]
            [ span [ class sideClass ] [ text (String.toUpper ord.side) ]
            , span [ class "saved-order-code" ] [ text ord.code ]
            , span [ class "saved-order-qty" ]
                [ text (Format.grouped 0 (toFloat ord.quantity) ++ " @ " ++ Format.fixed 2 ord.limitPrice) ]
            , span [ class "saved-order-total" ] [ text (Format.grouped 2 ord.totalAmount) ]
            ]
        , div [ class "saved-order-meta" ]
            [ span [ class "tone-faint" ] [ text ("Fee " ++ Format.grouped 2 ord.fee ++ " · " ++ ord.status) ]
            , span [ class "tone-faint" ] [ text (String.left 19 (String.replace "T" " " ord.createdAt)) ]
            ]
        ]


viewProfileModal : Maybe AuthUser -> ProfileModalState -> Html Msg
viewProfileModal mUser profile =
    case ( mUser, profile.open ) of
        ( Just user, True ) ->
            div [ class "modal-backdrop", onClick CloseProfileModal ]
                [ form
                    [ class "modal-card auth-card"
                    , stopClick
                    , onSubmit SubmitProfileUpdate
                    ]
                    [ div [ class "ticket-head" ]
                        [ div []
                            [ div [ class "ticket-title" ] [ text "Account" ]
                            , div [ class "ticket-sub" ] [ text user.email ]
                            ]
                        , button
                            [ type_ "button"
                            , class "icon-pill"
                            , attribute "aria-label" "Close account"
                            , onClick CloseProfileModal
                            ]
                            [ span [ class "icon icon-close" ] [] ]
                        ]
                    , div [ class "form-field" ]
                        [ label [ class "ticket-label" ] [ text "Display name" ]
                        , input
                            [ type_ "text"
                            , class "text-input"
                            , value profile.name
                            , onInput SetProfileName
                            ]
                            []
                        ]
                    , case profile.error of
                        Just err ->
                            div [ class "form-error" ] [ text err ]

                        Nothing ->
                            text ""
                    , button
                        [ type_ "submit"
                        , class "btn btn-primary btn-full"
                        , disabled profile.submitting
                        ]
                        [ text
                            (if profile.submitting then
                                "Saving..."

                             else
                                "Save changes"
                            )
                        ]
                    , div [ class "profile-danger-zone" ]
                        [ if profile.confirmDelete then
                            div [ class "review-box is-down" ]
                                [ div [ class "review-title tone-down" ] [ text "Delete account permanently?" ]
                                , div [ class "ticket-sub" ] [ text "Your credentials and active session will be removed." ]
                                , div [ class "review-actions" ]
                                    [ button
                                        [ type_ "button"
                                        , class "btn btn-secondary"
                                        , disabled profile.submitting
                                        , onClick CancelDeleteAccount
                                        ]
                                        [ text "Cancel" ]
                                    , button
                                        [ type_ "button"
                                        , class "btn btn-danger btn-grow"
                                        , disabled profile.submitting
                                        , onClick ConfirmDeleteAccount
                                        ]
                                        [ text "Delete permanently" ]
                                    ]
                                ]

                          else
                            button
                                [ type_ "button"
                                , class "btn btn-secondary btn-full tone-down"
                                , disabled profile.submitting
                                , onClick RequestDeleteAccount
                                ]
                                [ text "Delete account" ]
                        ]
                    ]
                ]

        _ ->
            text ""
