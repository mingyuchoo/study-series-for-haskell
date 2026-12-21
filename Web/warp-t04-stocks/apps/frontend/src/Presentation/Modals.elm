module Presentation.Modals exposing (viewAuthModal, viewBanner, viewOrdersModal, viewProfileModal, viewTicketModal)

import Application.Stocks as Stocks exposing (AuthFormMode(..), AuthModalState, BannerState, Model, Msg(..), ProfileModalState)
import Domain.Format as Format
import Domain.Stock exposing (AuthUser, SavedOrder, Stock)
import Domain.Ticket as Ticket exposing (Side(..), TicketState)
import Html exposing (Html, button, div, form, input, label, span, text)
import Html.Attributes exposing (attribute, class, disabled, placeholder, style, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit, stopPropagationOn)
import Json.Decode as Decode
import Presentation.Translations exposing (Translations)


stopClick : Html.Attribute Msg
stopClick =
    stopPropagationOn "click" (Decode.succeed ( CommandFinished (Ok ()), True ))


viewBanner : Translations -> BannerState -> Html Msg
viewBanner t banner =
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
            [ div [ class "toast-title" ] [ text (t.orderPlaced banner.side) ]
            , div [ class "toast-detail tabular" ]
                [ text
                    (t.orderPlacedDetail
                        (Format.grouped 0 (toFloat banner.quantity))
                        banner.code
                        (Format.price banner.tick banner.limitPrice)
                    )
                ]
            ]
        ]


viewTicketModal : Translations -> Stock -> TicketState -> Bool -> Html Msg
viewTicketModal t stock ticket wide =
    if not ticket.open then
        text ""

    else
        let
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
                    [ span [ class "ticket-title" ] [ text (t.ticketTitle ticket.side stock.code) ]
                    , span [ class "ticket-sub tabular" ] [ text t.ticketNote ]
                    ]
                , div [ class "segmented" ]
                    [ sideTab ticket.side Buy (t.sideVerb Buy)
                    , sideTab ticket.side Sell (t.sideVerb Sell)
                    ]
                , div [ class "ticket-group" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ] [ text t.limitPrice ]
                        , button
                            [ type_ "button"
                            , class "ticket-link tabular"
                            , onClick UseLastPrice
                            ]
                            [ text (t.useLastPrice (Format.price stock.tick stock.quote.last)) ]
                        ]
                    , div [ class "stepper-row" ]
                        [ button
                            [ type_ "button"
                            , class "stepper-btn"
                            , attribute "aria-label" t.lowerPrice
                            , onClick (NudgeTicketLimit -1)
                            ]
                            [ span [ class "icon icon-minus" ] [] ]
                        , div [ class "stepper-val tabular" ]
                            [ text (Format.price stock.tick ticket.limitPrice) ]
                        , button
                            [ type_ "button"
                            , class "stepper-btn"
                            , attribute "aria-label" t.raisePrice
                            , onClick (NudgeTicketLimit 1)
                            ]
                            [ span [ class "icon icon-plus" ] [] ]
                        ]
                    ]
                , div [ class "ticket-group" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ] [ text t.quantity ]
                        , span [ class "ticket-sub tabular" ]
                            [ text (t.shares (Format.grouped 0 (toFloat ticket.quantity))) ]
                        ]
                    , div [ class "qty-chips" ]
                        (List.map (qtyChip ticket.quantity) Ticket.quantities)
                    ]
                , div [ class "ticket-estimate" ]
                    [ div [ class "ticket-group-head" ]
                        [ span [ class "ticket-label" ]
                            [ text (t.estimatedAmount ticket.side) ]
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
                            (t.buyingPowerUsage
                                (Format.fixed 1 powerPct)
                                (Format.grouped 0 Ticket.buyingPower)
                            )
                        ]
                    ]
                , case ticket.error of
                    Just err ->
                        div [ class "form-error" ] [ text (t.failure err) ]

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
                                [ text (t.reviewTitle ticket.side (Format.grouped 0 (toFloat ticket.quantity)) stock.code) ]
                            , span [ class "review-tag tabular" ] [ text t.reviewTag ]
                            ]
                        , div [ class "review-lines" ]
                            [ reviewLine t.reviewLimit (Format.price stock.tick ticket.limitPrice) False
                            , reviewLine t.reviewFees (Format.grouped 2 fee) False
                            , reviewLine t.reviewTotal (Format.grouped 2 total) True
                            ]
                        , div [ class "review-actions" ]
                            [ button
                                [ type_ "button"
                                , class "btn btn-secondary"
                                , disabled ticket.submitting
                                , onClick (SetTicketReview False)
                                ]
                                [ text t.edit ]
                            , button
                                [ type_ "button"
                                , class "btn btn-primary btn-grow"
                                , disabled ticket.submitting
                                , onClick SubmitOrder
                                ]
                                [ text
                                    (if ticket.submitting then
                                        t.placing

                                     else
                                        t.placeOrder ticket.side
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
                        [ text (t.reviewOrder ticket.side) ]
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


viewAuthModal : Translations -> AuthModalState -> Html Msg
viewAuthModal t auth =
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
                                t.createAccount

                             else
                                t.signIn
                            )
                        ]
                    , button
                        [ type_ "button"
                        , class "icon-pill"
                        , attribute "aria-label" t.close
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
                        [ text t.signIn ]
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
                        [ text t.signUp ]
                    ]
                , if isSignUp then
                    div [ class "form-field" ]
                        [ label [ class "ticket-label" ] [ text t.fullName ]
                        , input
                            [ type_ "text"
                            , class "text-input"
                            , placeholder t.fullNamePlaceholder
                            , value auth.name
                            , onInput SetAuthName
                            ]
                            []
                        ]

                  else
                    text ""
                , div [ class "form-field" ]
                    [ label [ class "ticket-label" ] [ text t.email ]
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
                    [ label [ class "ticket-label" ] [ text t.password ]
                    , input
                        [ type_ "password"
                        , class "text-input"
                        , placeholder t.passwordPlaceholder
                        , value auth.password
                        , onInput SetAuthPassword
                        ]
                        []
                    ]
                , case auth.error of
                    Just err ->
                        div [ class "form-error" ] [ text (t.failure err) ]

                    Nothing ->
                        text ""
                , button
                    [ type_ "submit"
                    , class "btn btn-primary btn-full"
                    , disabled auth.submitting
                    ]
                    [ text
                        (if auth.submitting then
                            t.submitting

                         else if isSignUp then
                            t.createAccount

                         else
                            t.signIn
                        )
                    ]
                ]
            ]


viewOrdersModal : Translations -> Model -> Html Msg
viewOrdersModal t model =
    if not model.ordersOpen then
        text ""

    else
        div [ class "modal-backdrop", onClick CloseOrdersModal ]
            [ div [ class "modal-card orders-card", stopClick ]
                [ div [ class "ticket-head" ]
                    [ div []
                        [ div [ class "ticket-title" ] [ text t.savedOrders ]
                        , div [ class "ticket-sub" ]
                            [ text
                                (case model.authUser of
                                    Just u ->
                                        u.name ++ " (" ++ u.email ++ ") · SQLite"

                                    Nothing ->
                                        t.guestSession ++ " · SQLite"
                                )
                            ]
                        ]
                    , button
                        [ type_ "button"
                        , class "icon-pill"
                        , attribute "aria-label" t.closeOrders
                        , onClick CloseOrdersModal
                        ]
                        [ span [ class "icon icon-close" ] [] ]
                    ]
                , if model.ordersLoading then
                    div [ class "watchlist-empty" ] [ text t.loadingOrders ]

                  else if List.isEmpty model.orders then
                    div [ class "watchlist-empty" ] [ text t.noOrders ]

                  else
                    div [ class "orders-list" ] (List.map (viewOrderRow t) model.orders)
                ]
            ]


viewOrderRow : Translations -> SavedOrder -> Html Msg
viewOrderRow t ord =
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
            [ span [ class sideClass ] [ text (t.orderSideTag ord.side) ]
            , span [ class "saved-order-code" ] [ text ord.code ]
            , span [ class "saved-order-qty" ]
                [ text (Format.grouped 0 (toFloat ord.quantity) ++ " @ " ++ Format.fixed 2 ord.limitPrice) ]
            , span [ class "saved-order-total" ] [ text (Format.grouped 2 ord.totalAmount) ]
            ]
        , div [ class "saved-order-meta" ]
            [ span [ class "tone-faint" ] [ text (t.feeAndStatus (Format.grouped 2 ord.fee) ord.status) ]
            , span [ class "tone-faint" ] [ text (String.left 19 (String.replace "T" " " ord.createdAt)) ]
            ]
        ]


viewProfileModal : Translations -> Maybe AuthUser -> ProfileModalState -> Html Msg
viewProfileModal t mUser profile =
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
                            [ div [ class "ticket-title" ] [ text t.account ]
                            , div [ class "ticket-sub" ] [ text user.email ]
                            ]
                        , button
                            [ type_ "button"
                            , class "icon-pill"
                            , attribute "aria-label" t.closeAccount
                            , onClick CloseProfileModal
                            ]
                            [ span [ class "icon icon-close" ] [] ]
                        ]
                    , div [ class "form-field" ]
                        [ label [ class "ticket-label" ] [ text t.displayName ]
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
                            div [ class "form-error" ] [ text (t.failure err) ]

                        Nothing ->
                            text ""
                    , button
                        [ type_ "submit"
                        , class "btn btn-primary btn-full"
                        , disabled profile.submitting
                        ]
                        [ text
                            (if profile.submitting then
                                t.saving

                             else
                                t.saveChanges
                            )
                        ]
                    , div [ class "profile-danger-zone" ]
                        [ if profile.confirmDelete then
                            div [ class "review-box is-down" ]
                                [ div [ class "review-title tone-down" ] [ text t.deleteConfirmTitle ]
                                , div [ class "ticket-sub" ] [ text t.deleteConfirmDetail ]
                                , div [ class "review-actions" ]
                                    [ button
                                        [ type_ "button"
                                        , class "btn btn-secondary"
                                        , disabled profile.submitting
                                        , onClick CancelDeleteAccount
                                        ]
                                        [ text t.cancel ]
                                    , button
                                        [ type_ "button"
                                        , class "btn btn-danger btn-grow"
                                        , disabled profile.submitting
                                        , onClick ConfirmDeleteAccount
                                        ]
                                        [ text t.deletePermanently ]
                                    ]
                                ]

                          else
                            button
                                [ type_ "button"
                                , class "btn btn-secondary btn-full tone-down"
                                , disabled profile.submitting
                                , onClick RequestDeleteAccount
                                ]
                                [ text t.deleteAccount ]
                        ]
                    ]
                ]

        _ ->
            text ""
