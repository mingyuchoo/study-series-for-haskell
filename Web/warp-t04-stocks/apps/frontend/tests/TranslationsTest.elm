module TranslationsTest exposing (suite)

import Domain.Failure exposing (Failure(..))
import Domain.Language as Language exposing (Language(..))
import Domain.Stock exposing (ChartPeriod(..), ThemeMode(..))
import Domain.Ticket exposing (Side(..))
import Expect
import Presentation.Translations as Translations
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Language and translations"
        [ describe "Domain.Language"
            [ test "parses stored and browser language tags, defaulting to English" <|
                \_ ->
                    List.map Language.parseLanguage [ "ko", "ko-KR", "KO", "en", "en-US", "fr", "" ]
                        |> Expect.equal [ Korean, Korean, Korean, English, English, English, English ]
            , test "round-trips language ids" <|
                \_ ->
                    List.map (Language.languageId >> Language.parseLanguage) [ English, Korean ]
                        |> Expect.equal [ English, Korean ]
            , test "toggles between the two languages" <|
                \_ ->
                    ( Language.toggleLanguage English, Language.toggleLanguage Korean )
                        |> Expect.equal ( Korean, English )
            ]
        , describe "Presentation.Translations"
            [ test "renders English labels" <|
                \_ ->
                    let
                        t =
                            Translations.forLanguage English
                    in
                    [ t.appTitle
                    , t.ordersCount 3
                    , t.switchTheme ThemeDark
                    , t.period Intraday
                    , t.sector "industry"
                    , t.orderPlaced Buy
                    , t.placeOrder Sell
                    , t.orderPlacedDetail "500" "ORBX" "48.20"
                    ]
                        |> Expect.equal
                            [ "Stocks"
                            , "Orders (3)"
                            , "Switch theme (Dark)"
                            , "Intraday"
                            , "Industrials"
                            , "Buy order placed"
                            , "Place sell order"
                            , "500 ORBX at 48.20 · saved to SQLite"
                            ]
            , test "renders Korean labels" <|
                \_ ->
                    let
                        t =
                            Translations.forLanguage Korean
                    in
                    [ t.appTitle
                    , t.ordersCount 3
                    , t.switchTheme ThemeDark
                    , t.period Intraday
                    , t.sector "industry"
                    , t.orderPlaced Buy
                    , t.placeOrder Sell
                    , t.orderPlacedDetail "500" "ORBX" "48.20"
                    ]
                        |> Expect.equal
                            [ "주식"
                            , "주문 (3)"
                            , "테마 전환 (다크)"
                            , "당일"
                            , "산업재"
                            , "매수 주문 완료"
                            , "매도 주문하기"
                            , "ORBX 500주 · 48.20 · SQLite에 저장됨"
                            ]
            , test "keeps unknown sector ids untranslated in both languages" <|
                \_ ->
                    List.map (\language -> (Translations.forLanguage language).sector "crypto") [ English, Korean ]
                        |> Expect.equal [ "crypto", "crypto" ]
            , test "translates known server rejections and falls back to the server text" <|
                \_ ->
                    let
                        korean =
                            (Translations.forLanguage Korean).failure

                        english =
                            (Translations.forLanguage English).failure
                    in
                    [ english (RejectedByServer "Invalid email or password.")
                    , korean (RejectedByServer "Invalid email or password.")
                    , korean (RejectedByServer "Something new")
                    , korean RequestTimedOut
                    , english (UnexpectedStatus 503)
                    , korean DisplayNameMissing
                    ]
                        |> Expect.equal
                            [ "Invalid email or password."
                            , "이메일 또는 비밀번호가 올바르지 않습니다."
                            , "Something new"
                            , "요청 시간이 초과되었습니다."
                            , "Request failed (503)."
                            , "이름을 입력해 주세요."
                            ]
            ]
        ]
