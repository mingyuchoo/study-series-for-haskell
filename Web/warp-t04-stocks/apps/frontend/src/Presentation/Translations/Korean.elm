module Presentation.Translations.Korean exposing (catalog)

import Domain.Failure exposing (Failure(..))
import Domain.Stock exposing (ChartPeriod(..), ThemeMode(..))
import Domain.Ticket exposing (Side(..))
import Presentation.Translations.Catalog exposing (Catalog)


catalog : Catalog
catalog =
    { appTitle = "주식"
    , back = "뒤로"
    , connecting = "시세 스트림에 연결하는 중..."
    , savedOrders = "저장된 주문"
    , ordersCount = \count -> "주문 (" ++ String.fromInt count ++ ")"
    , themeName = themeName
    , themeTitle = \mode -> "테마: " ++ themeName mode
    , switchTheme = \mode -> "테마 전환 (" ++ themeName mode ++ ")"
    , languageCode = "KO"
    , switchLanguage = "영어로 언어 전환"
    , accountSettings = "계정 설정"
    , logOut = "로그아웃"
    , signIn = "로그인"
    , signUp = "회원가입"
    , hideBreadth = "등락 현황 숨기기"
    , showBreadth = "등락 현황 보기"
    , composite = "종합지수"
    , tradingSession = "거래 세션"
    , sessionDay = \sessionNo -> String.fromInt sessionNo ++ "일차"
    , breadthUp = \count -> "상승 " ++ String.fromInt count
    , breadthFlat = \count issues -> "보합 " ++ String.fromInt count ++ " · 전체 " ++ String.fromInt issues ++ "종목"
    , breadthDown = \count -> "하락 " ++ String.fromInt count
    , sector = sector
    , pauseUnavailable = "일시정지는 내 마켓에서만 할 수 있습니다"
    , pauseMarket = "마켓 일시정지"
    , resumeMarket = "마켓 재개"
    , nothingHere = "지금은 표시할 종목이 없습니다"
    , watchlistFooter = \stats -> "가상 기업 시뮬레이션 · 틱 50 ms · " ++ stats
    , detailFooter = \stats -> "시뮬레이션 · " ++ stats
    , telemetry = telemetry
    , filterAll = \count -> "전체 " ++ String.fromInt count
    , filterGainers = \count -> "상승 " ++ String.fromInt count
    , filterLosers = \count -> "하락 " ++ String.fromInt count
    , filterActive = "거래 상위"
    , changeToday = \change -> "오늘 " ++ change
    , sideVerb = sideVerb
    , statOpen = "시가"
    , statPrevClose = "전일 종가"
    , statAvgPrice = "평균가"
    , statAmplitude = "변동폭"
    , statVolume = "거래량"
    , statTurnover = "거래대금"
    , statHigh120 = "120일 최고"
    , statLow120 = "120일 최저"
    , fewerFigures = "지표 접기"
    , moreFigures = "지표 더 보기"
    , dayLow = \price -> "저 " ++ price
    , dayHigh = \price -> "고 " ++ price
    , period = period
    , legendPrice = "가격"
    , legendAvg = "평균"
    , legendVol = "거래량"
    , orderBook = "호가"
    , showTenLevels = "10단계 보기"
    , showFiveLevels = "5단계 보기"
    , bidShare = \share -> "매수 " ++ String.fromInt share ++ "%"
    , spread = \price -> "스프레드 " ++ price
    , askShare = \share -> String.fromInt share ++ "% 매도"
    , colLevel = "단계"
    , colPrice = "가격"
    , colSize = "수량"
    , colTotal = "누적"
    , colTime = "시간"
    , timeAndSales = "체결"
    , blocksNote = "대량 ≥ 8000"
    , atAsk = "매도호가 체결"
    , atBid = "매수호가 체결"
    , blocks = "대량"
    , depth = "호가 잔량"
    , depthNote = "±12틱 · 누적"
    , bids = "매수"
    , asks = "매도"
    , imbalance = "불균형"
    , tradeFlow = "체결 흐름"
    , flowNote = "매도 ← · → 매수"
    , bucketSmall = "소형"
    , bucketMedium = "중형"
    , bucketLarge = "대형"
    , bucketBlock = "대량"
    , largeOrderFlow = \amount -> " 순매수 · 대형 주문 " ++ amount
    , ranges = "가격 범위"
    , rangesNote = "저가 → 고가 · 매초 갱신"
    , ticketTitle = \side code -> code ++ " " ++ sideVerb side
    , ticketNote = "시뮬레이션 · SQLite에 저장"
    , limitPrice = "지정가"
    , useLastPrice = \price -> "현재가 " ++ price ++ " 적용"
    , lowerPrice = "가격 낮추기"
    , raisePrice = "가격 올리기"
    , quantity = "수량"
    , shares = \count -> count ++ "주"
    , estimatedAmount = estimatedAmount
    , buyingPowerUsage = \share power -> "매수 가능 금액 " ++ power ++ "의 " ++ share ++ "%"
    , reviewTitle = \side count code -> code ++ " " ++ count ++ "주 " ++ sideVerb side
    , reviewTag = "지정가 · 당일"
    , reviewLimit = "지정가"
    , reviewFees = "수수료(예상)"
    , reviewTotal = "합계"
    , edit = "수정"
    , placing = "주문 중..."
    , placeOrder = \side -> sideVerb side ++ " 주문하기"
    , reviewOrder = \side -> sideVerb side ++ " 주문 검토"
    , createAccount = "계정 만들기"
    , close = "닫기"
    , fullName = "이름"
    , fullNamePlaceholder = "김민준"
    , email = "이메일"
    , password = "비밀번호"
    , passwordPlaceholder = "6자 이상"
    , submitting = "제출 중..."
    , guestSession = "게스트 세션"
    , closeOrders = "주문 내역 닫기"
    , loadingOrders = "저장된 주문을 불러오는 중..."
    , noOrders = "아직 저장된 모의 주문이 없습니다."
    , orderSideTag = orderSideTag
    , feeAndStatus = \fee status -> "수수료 " ++ fee ++ " · " ++ orderStatus status
    , account = "계정"
    , closeAccount = "계정 닫기"
    , displayName = "표시 이름"
    , saving = "저장 중..."
    , saveChanges = "변경 사항 저장"
    , deleteConfirmTitle = "계정을 영구 삭제할까요?"
    , deleteConfirmDetail = "로그인 정보와 현재 세션이 삭제됩니다."
    , cancel = "취소"
    , deletePermanently = "영구 삭제"
    , deleteAccount = "계정 삭제"
    , orderPlaced = \side -> sideVerb side ++ " 주문 완료"
    , orderPlacedDetail = \count code price -> code ++ " " ++ count ++ "주 · " ++ price ++ " · SQLite에 저장됨"
    , failure = failure
    }


themeName : ThemeMode -> String
themeName mode =
    case mode of
        ThemeSystem ->
            "자동"

        ThemeLight ->
            "라이트"

        ThemeDark ->
            "다크"


sector : String -> String
sector sectorId =
    case sectorId of
        "tech" ->
            "기술"

        "health" ->
            "헬스케어"

        "finance" ->
            "금융"

        "consumer" ->
            "소비재"

        "industry" ->
            "산업재"

        "energy" ->
            "에너지"

        _ ->
            sectorId


telemetry : String -> Int -> Int -> String
telemetry milliseconds updates fps =
    milliseconds
        ++ " ms/틱 · 초당 시세 "
        ++ String.fromInt updates
        ++ "건 · "
        ++ String.fromInt fps
        ++ " FPS"


sideVerb : Side -> String
sideVerb side =
    case side of
        Buy ->
            "매수"

        Sell ->
            "매도"


period : ChartPeriod -> String
period chartPeriod =
    case chartPeriod of
        Intraday ->
            "당일"

        Minute1 ->
            "1분"

        Minute5 ->
            "5분"

        Minute15 ->
            "15분"

        Daily1D ->
            "1일"


estimatedAmount : Side -> String
estimatedAmount side =
    case side of
        Buy ->
            "예상 매수 금액"

        Sell ->
            "예상 매도 금액"


orderSideTag : String -> String
orderSideTag sideId =
    case sideId of
        "buy" ->
            "매수"

        "sell" ->
            "매도"

        _ ->
            sideId


orderStatus : String -> String
orderStatus status =
    case status of
        "filled" ->
            "체결"

        _ ->
            status


failure : Failure -> String
failure reason =
    case reason of
        RequestTimedOut ->
            "요청 시간이 초과되었습니다."

        NetworkUnavailable ->
            "네트워크 오류가 발생했습니다."

        InvalidUrl url ->
            "잘못된 URL입니다: " ++ url

        UnexpectedStatus statusCode ->
            "요청에 실패했습니다 (" ++ String.fromInt statusCode ++ ")."

        UnreadableResponse detail ->
            "서버 응답을 해석할 수 없습니다: " ++ detail

        RejectedByServer message ->
            serverMessage message

        DisplayNameMissing ->
            "이름을 입력해 주세요."


serverMessage : String -> String
serverMessage message =
    case message of
        "Name is required." ->
            "이름을 입력해 주세요."

        "Please enter a valid email address." ->
            "올바른 이메일 주소를 입력해 주세요."

        "Password must be at least 6 characters." ->
            "비밀번호는 6자 이상이어야 합니다."

        "An account with that email already exists." ->
            "이미 해당 이메일로 가입된 계정이 있습니다."

        "Invalid email or password." ->
            "이메일 또는 비밀번호가 올바르지 않습니다."

        "Authentication required." ->
            "로그인이 필요합니다."

        "Unknown stock symbol." ->
            "알 수 없는 종목 코드입니다."

        "Limit price must be positive." ->
            "지정가는 0보다 커야 합니다."

        "Quantity must be between 1 and 1,000,000." ->
            "수량은 1 이상 1,000,000 이하여야 합니다."

        "Sign in to pause or resume your market" ->
            "마켓을 일시정지하거나 재개하려면 로그인하세요."

        "User not found" ->
            "사용자를 찾을 수 없습니다."

        "Invalid user data" ->
            "사용자 정보가 올바르지 않습니다."

        _ ->
            message
