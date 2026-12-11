# 시장 데이터 영속화 설계안 (Simulation → SQLite → API → Frontend)

- 작성일: 2026-12-12
- 대상: `apps/backend`, `apps/frontend`
- 상태: 확정 (Rev.3, 미결 사항 없음)

## 0. 확정된 결정 (2026-12-12)

| 항목 | 결정 |
|------|------|
| 장 마감 처리 | 16:00이 되면 **다음 세션으로 넘긴다** (분봉을 일봉으로 집계하고 세션 번호를 증가) |
| 보존 기간 | **모두 남긴다** (삭제 정책 없음) |
| 시장 단위 | **사용자별로 시장을 구분한다** |
| 비로그인 사용자 | **공용 게스트 시장 1개**를 함께 보고, 일시정지는 할 수 없다 |
| 동시 시뮬레이션 시장 수 | **상한을 두지 않는다** |

## 1. 배경과 목표

### 1.1 현재 구조

```
브라우저 탭 ──SSE GET /api/market/stream──▶ withTabSession (탭마다 1개)
                                              │ randomIO 시드
                                              ▼
                                   MarketState (TVar, 메모리)
                                              │ 50ms마다 stepMarket (순수)
                                              ▼
                                   encodeTickEvent ──SSE──▶ 브라우저
```

- `Infrastructure.Market.SessionEngine`이 **SSE 연결(탭)마다 독립된 시장**을 만든다. 탭을 닫으면 사라진다.
- 시세, 분봉, 호가, 체결, 지표는 모두 메모리에만 있다. `/api/stocks/:code/history`도 메모리를 읽는다.
- 호가, 체결 테이프, 체결 강도는 **포커스된 종목 1개만** 시뮬레이션한다.
- 시장 시계는 16:00 이후에도 계속 증가한다 (장 마감 처리 없음).
- SQLite에는 `users`, `user_credentials`, `auth_sessions`, `orders`만 있다.

### 1.2 목표

1. 랜덤으로 생성한 시장 데이터를 **사용자별 시장 단위로 SQLite에 저장**하고, SQLite를 기준 데이터(source of truth)로 삼는다.
2. 프론트엔드는 **백엔드 API를 통해 DB에 저장된 데이터**를 받아 화면에 보여준다.
3. 서버를 재시작하거나 다시 로그인해도 사용자의 시장 상태와 이력이 이어진다.
4. 장 마감이 되면 다음 세션으로 넘어가고, 모든 세션 이력을 남긴다.
5. `AGENTS.md` 규칙을 지킨다. 순수 도메인과 부수효과를 분리하고, 포트·어댑터 경계를 두고, 의존 방향은 안쪽으로만 향한다.

### 1.3 비목표

- 실제 시세 연동
- 다중 서버 인스턴스 (SQLite 단일 writer 전제)
- 주문 체결 엔진 (`orders`는 지금처럼 기록만 한다)

## 2. 핵심 결정

| # | 결정 | 근거 |
|---|------|------|
| D1 | 시장 단위를 **탭 → 사용자**로 바꾼다. 로그인 사용자는 자기 시장을 1개 가진다. 같은 사용자의 여러 탭은 같은 시장을 본다 | 사용자별로 구분하라는 결정. 시장이 DB에 있는 사용자 소유물이 된다 |
| D2 | 비로그인 사용자는 **공용 게스트 시장 1개**를 함께 본다 (`owner_user_id IS NULL`) | 로그인 전에도 지금처럼 화면을 볼 수 있어야 한다. 쿠키 단위 임시 시장을 만들면 "모두 남기기" 정책과 합쳐져 버려진 데이터가 끝없이 쌓이므로 채택하지 않는다 |
| D3 | 시장 시뮬레이터는 **구독자가 있는 동안만** 돈다. 마지막 구독자가 떠나고 유예 시간(30초)이 지나면 멈추고, 다음 접속 때 체크포인트에서 이어간다. 동시에 도는 시장 수에는 **상한을 두지 않는다** | 부하가 전체 사용자 수가 아니라 접속 중인 사용자 수에만 비례한다. 시장 시계는 시뮬레이션 시계라 오프라인 동안 흐르지 않아도 된다 |
| D4 | **쓰기 경로**: 시뮬레이터 → 순수 변환 → 커밋 → **커밋 뒤에** 발행 (write-then-publish) | 클라이언트가 보는 데이터는 모두 DB에 이미 저장된 상태가 된다 |
| D5 | 모든 시장의 쓰기를 **그룹 커밋 writer 1개**가 모아 틱 주기마다 트랜잭션 1개로 커밋한다 | SQLite writer는 1개뿐이다. 활성 시장 수가 늘어도 초당 트랜잭션 수는 20개로 고정된다 |
| D6 | **읽기 경로**: 첫 화면과 이력은 REST로 DB에서 조회하고, 그 뒤 실시간 변경분은 SSE로 받는다 | 50ms 틱을 DB 폴링으로 처리하면 비용이 크다. SSE 프레임은 이미 커밋된 배치다 |
| D7 | 호가, 체결, 체결 강도를 **전 종목**에 대해 시뮬레이션한다 | 같은 시장을 여러 탭이 서로 다른 포커스로 볼 수 있으므로, 포커스는 뷰 개념이 된다 |
| D8 | 포커스는 **구독자(탭)별 필터**로 둔다 | 탭마다 다른 종목을 볼 수 있다 |
| D9 | 일시정지는 **시장 소유자가 자기 시장을 멈추는 서버 기능**으로 유지한다. 게스트 시장은 멈출 수 없다 | 시장이 사용자 소유이므로 멈춰도 다른 사용자에게 영향이 없다 |
| D10 | 틱마다 시세 이력 행을 쌓지 **않는다**. 최신 시세는 upsert하고, 이력은 분봉·일봉·체결·1초 지표로 남긴다 | 보존 기간이 "모두"이므로 쓰기 증폭과 DB 크기 증가를 구조적으로 억제한다 |
| D11 | 호가는 매 틱 SSE로만 보내고, DB에는 **1초(pulse)마다 최신 스냅샷**만 덮어쓴다 | 가장 휘발성이 큰 데이터다. 유일하게 커밋보다 먼저 전송되는 데이터로 명시한다 |
| D12 | 세션은 날짜 대신 **시장별 세션 번호**(`session_no`, 1부터)로 식별한다 | 시뮬레이션 시장이라 실제 날짜와 관계가 없다. 기존 일봉의 `candleT`(1..120 일 인덱스)와도 맞는다 |

## 3. 목표 아키텍처

### 3.1 데이터 흐름

```
           ┌──────────────── Infrastructure ────────────────────────────┐
           │ MarketSupervisor : Map MarketId RunningMarket               │
           │   구독자 0 → 1 : 시뮬레이터 스레드 시작 (bootMarket)          │
           │   구독자 1 → 0 : 30초 유예 후 정지                           │
           │                                                             │
           │   시뮬레이터 스레드 (시장마다 1개, 50ms 타이머)                │
           │        │ advanceMarket                                      │
           └────────┼────────────────────────────────────────────────────┘
                    ▼
┌──────────────────── Application ──────────────────────────────────────┐
│ MarketSimulationService.advanceMarket marketId                         │
│   1. stepMarket / rolloverSession  (Domain, 순수)                      │
│   2. toWriteBatch                  (Domain, 순수)                      │
│   3. repoSaveBatch                 (MarketRepositoryPort, 커밋까지 대기) │
│   4. feedPublish                   (MarketFeedPort, 커밋 후 발행)        │
└───────────────────────────────────────────────────────────────────────┘
                    │                                │
                    ▼                                ▼
   MarketRepositoryAdapter ──▶ GroupCommitWriter   MarketBroadcast
   (SQL 작성)                  (TBQueue, 50ms 창,   (시장별 broadcast TChan)
                               트랜잭션 1개로 커밋)           │
                    ▲                                        ▼
                    │ REST 조회                     MarketStream (SSE, 포커스 필터)
     MarketQueryService ◀── AppRouter ──────────────────────┘
                                 ▲   쿠키로 시장 결정 (MarketResolver)
                                 │
                             Frontend
            1) GET /api/market/snapshot   2) SSE /api/market/stream?since=N
```

### 3.2 레이어별 모듈 배치

| 레이어 | 모듈 | 상태 | 책임 |
|--------|------|------|------|
| Domain | `Domain.MarketTypes` | 변경 | `Trade.tradeCode`, `StockMicro`, `MarketId`, `SessionClose` 추가 |
| Domain | `Domain.Simulation` | 변경 | 전 종목 micro 시뮬레이션 (D7) |
| Domain | `Domain.Session` | **신규** | 장 마감 판정과 다음 세션 생성 (순수) |
| Domain | `Domain.MarketRecord` | **신규** | 쓰기 배치, 체크포인트, 복원 (순수) |
| Domain | `Domain.MarketQuery` | **신규** | 조회 파라미터 검증 (순수) |
| Domain | `Domain.MarketAccess` | **신규** | 시장 소유와 권한 판정 (순수) |
| Application | `Application.Ports` | 변경 | `MarketRepositoryPort`, `MarketFeedPort` 추가 |
| Application | `Application.MarketSimulationService` | **신규** | 부팅(복원 또는 시드), 틱 진행, 세션 전환 |
| Application | `Application.MarketQueryService` | **신규** | 스냅샷, 캔들, 체결, 지표, 세션 조회 |
| Application | `Application.MarketAccessService` | **신규** | 요청 주체에 따라 시장 결정, 없으면 생성 |
| Adapters | `Adapters.Repository.MarketRepositoryAdapter` | **신규** | SQLite 구현 |
| Adapters | `Adapters.Web.MarketStream` | 변경 | 탭 시뮬레이션 루프를 구독자 루프로 교체 |
| Adapters | `Adapters.Web.JsonCodec` | 변경 | 스냅샷, 캔들, 체결, 세션 인코더 |
| Adapters | `Adapters.Web.AppRouter` | 변경 | 라우트 추가와 정리 |
| Infrastructure | `Infrastructure.Market.MarketSupervisor` | **신규** | 시장별 시뮬레이터 스레드의 시작, 정지, 일시정지 |
| Infrastructure | `Infrastructure.Market.MarketBroadcast` | **신규** | 시장별 브로드캐스트와 구독자 레지스트리 |
| Infrastructure | `Infrastructure.Market.SessionEngine` | **삭제** | 기능을 위 두 모듈로 분리해 넘긴다 |
| Infrastructure | `Infrastructure.Database.GroupCommitWriter` | **신규** | 쓰기 요청을 모아 커밋하고 요청마다 완료를 알린다 |
| Infrastructure | `Infrastructure.Database.Schema` | **신규** | `createSchema`를 분리하고 시장 테이블을 추가 |
| Infrastructure | `Infrastructure.Config.AppConfig` | 변경 | `DB_PATH`, `MARKET_AUTORUN`, `MARKET_IDLE_GRACE_SECONDS` |

의존 방향은 `Infrastructure → Adapters → Application → Domain`이다. `Application`은 `sqlite-simple`, `stm`, `wai`를 import하지 않는다.

## 4. 도메인 설계 (순수)

### 4.1 `Domain.MarketTypes` 변경

```haskell
newtype MarketId = MarketId Int

data MarketOwner
  = OwnedBy !Int
  | Guest

data Trade = Trade
  { tradeId :: !Int
  , tradeCode :: !T.Text
  , tradeT :: !Int
  , tradePrice :: !Double
  , tradeSize :: !Int
  , tradeSide :: !Int
  }

data StockMicro = StockMicro
  { microDepth :: !(IntMap.IntMap Double)
  , microTargets :: !(IntMap.IntMap Double)
  , microBook :: !OrderBook
  , microTrades :: ![Trade]
  , microFlow :: !TradeFlow
  }

data SessionClose = SessionClose
  { closedSessionNo :: !Int
  , closedDailyCandles :: ![(T.Text, Candle)]
  }
```

`MarketState`의 변경 사항은 다음과 같다.

- `marketFocused`, `marketDepth`, `marketTargets`, `marketBook`, `marketTrades`, `marketFlow`는 `marketMicro :: Map.Map T.Text StockMicro` 하나로 바꾼다.
- `marketSessionNo :: Int`를 추가한다.
- `focusStock`은 도메인에서 빠진다. 어느 종목을 보여줄지는 어댑터의 필터가 정한다.

`TickDelta`의 변경 사항은 다음과 같다.

- `deltaBook`을 `deltaBooks :: Map T.Text OrderBook`으로 바꾼다.
- `deltaSessionClose :: Maybe SessionClose`를 추가한다.
- `PulseDelta.pulseFlow`를 `pulseFlows :: Map T.Text TradeFlow`로 바꾼다.

### 4.2 `Domain.Session` (신규, 2단계 완료): 장 마감과 세션 전환

```haskell
isSessionOver :: Int -> Bool
sessionDailyCandle :: Stock -> Candle
rollDailyHistory :: Candle -> [Candle] -> [Candle]
openNextSession :: Stock -> RngState -> (Stock, Candle, RngState)
```

`Domain.Session`은 종목 단위 규칙만 담는다. 시장 단위 전환은 `Domain.Simulation`의 `openNextMarketSession`이 맡는다. 모듈 순환을 피하기 위해서다.

`isSessionOver clock`은 `clock >= closeSeconds`이면 참이다.

세션 전환 절차는 다음과 같다.

1. **일봉 생성** (`sessionDailyCandle`): 종목의 당일 시세(Quote)를 그대로 일봉으로 만든다. o는 시가, h·l은 고가·저가, c는 현재가, v는 거래량, a는 거래대금/거래량이다. 분봉을 다시 집계하지 않는 이유는, 시세는 매 체결의 고가·저가를 반영하지만 분봉은 틱의 마지막 체결가만 반영하기 때문이다.
2. **일봉 이력 이동** (`rollDailyHistory`): 메모리의 `stockDays`에서 `candleT`는 **"며칠 전"을 뜻하는 상대값**이다 (120 = 가장 오래된 날, 1 = 어제). 차트는 이 값을 "Nd ago"로 표시한다. 세션이 바뀌면 기존 일봉의 `candleT`를 모두 1씩 늘리고, 방금 끝난 세션을 `candleT = 1`로 맨 끝에 붙인 뒤, 최근 120개만 남긴다.
3. **새 시세** (`openNextSession`):
   - `prevClose`는 직전 세션의 종가다.
   - 시가는 `prevClose × (1 + gauss × σ × 4)`이며, 기존 `makeStock`과 같은 갭 규칙이다.
   - `high = low = last = open`, `volume = turnover = 0`이다.
   - `anchor`는 `prevClose`로 되돌리고, `stockMinutes`는 비운다.
4. **시장 단위 전환** (`openNextMarketSession`):
   - `marketClock`을 `openSeconds`(09:30)로 되돌리고 `marketSessionNo`를 1 늘린다.
   - 지수, 등락 종목 수, 업종 평균, 기타 종목 벡터를 새 시세 기준으로 다시 계산한다.
   - 전 종목의 호가와 체결 강도를 새 시가 기준으로 다시 깔고, 테이프를 비운다.
   - `marketTicks`(SSE 커서)와 `marketTradeId`는 세션이 바뀌어도 계속 증가한다.
5. 첫 세션만 기존처럼 `startSeconds`(10:12)에서 시작하고, 장 시작 이후 분봉을 미리 채운다.

`stepMarket`은 한 틱을 진행한 뒤 `isSessionOver`를 확인한다. 참이면 `openNextMarketSession`을 적용하고 `deltaSessionClose`를 채운다. 따라서 그 틱의 `deltaClock`은 16:00이고, 결과 상태의 시계는 09:30이다. RNG가 상태 안에서 이어지므로 세션 전환도 결정적이다.

**DB 저장 시 일자 번호 (3단계에서 반영)**: DB의 `candles_daily.day_index`는 **절대값**이다. 기준 120일은 오래된 날부터 1..120이고, 세션 n이 끝나서 생긴 일봉은 120 + n이다. 세션 s에서 "며칠 전" 값은 `(120 + s) - day_index`이다. 이 변환은 리포지토리 또는 조회 계층에서 한다.

### 4.3 `Domain.MarketRecord` (신규, 3단계 완료)

```haskell
data MarketCheckpoint = MarketCheckpoint
  { checkpointSessionNo :: !Int
  , checkpointClock :: !Int
  , checkpointTicks :: !Int
  , checkpointPulse :: !Int
  , checkpointComposite :: !Double
  , checkpointLastMean :: !Double
  , checkpointBreadth :: !Breadth
  , checkpointSectors :: ![SectorMean]
  , checkpointOthers :: !(VU.Vector Double)
  , checkpointTradeId :: !Int
  , checkpointRng :: !Word32
  , checkpointUpdatesInSecond :: !Int
  }

data MarketWriteBatch = MarketWriteBatch
  { batchMarketId :: !MarketId
  , batchCheckpoint :: !MarketCheckpoint
  , batchTickSessionNo :: !Int
  , batchQuotes :: ![(T.Text, Quote)]
  , batchMinuteCandles :: ![(T.Text, Candle)]
  , batchTrades :: ![Trade]
  , batchBooks :: !(Map.Map T.Text OrderBook)
  , batchFlows :: !(Map.Map T.Text TradeFlow)
  , batchPulse :: !(Maybe PulseRecord)
  , batchSessionClose :: !(Maybe SessionClose)
  }

data StoredMarket = StoredMarket
  { storedCheckpoint :: !MarketCheckpoint
  , storedRunning :: !Bool
  , storedStocks :: ![Stock]
  , storedRecentTrades :: !(Map.Map T.Text [Trade])
  , storedFlows :: !(Map.Map T.Text TradeFlow)
  }

checkpointOf :: MarketState -> MarketCheckpoint
toWriteBatch :: MarketId -> MarketState -> TickDelta -> MarketWriteBatch
toStoredMarket :: Bool -> MarketState -> StoredMarket
restoreMarket :: StoredMarket -> MarketState
absoluteDayIndex :: Int -> Int -> Int
daysAgoAt :: Int -> Int -> Int
closedSessionDayIndex :: SessionClose -> Int
```

**체크포인트**:
- 등락 종목 수(`breadth`)와 업종 평균(`sectors`)도 체크포인트에 넣는다. 이 둘은 pulse 틱에서만 바뀌므로 현재 시세로 다시 계산하면 저장 시점의 값과 달라진다.
- 실행 여부(`running`)는 시뮬레이션 상태가 아니라 런타임 상태라서 체크포인트에서 뺐다. 대신 `StoredMarket.storedRunning`에 담고, 저장은 별도 포트 함수로 한다 (§5.1).

**쓰기 배치 (`toWriteBatch`)**:
- 일반 틱: 바뀐 시세와 현재 분봉, 새 체결, 체크포인트만 담는다.
- pulse 틱(1초): 위 내용에 더해 **전 종목**의 호가·체결 강도 스냅샷과 지표 레코드(`PulseRecord`)를 담는다.
- 세션 전환 틱:
  - 분봉과 체결은 마감된 세션의 것이므로 `batchTickSessionNo`에 마감된 세션 번호를 넣는다. 체크포인트의 세션 번호는 새 세션이다.
  - 시세는 새 세션의 시가 시세 22개를 모두 담는다.
  - 호가와 체결 강도도 전 종목 스냅샷을 담는다.

**복원 (`restoreMarket`)**:
- 시뮬레이터 내부 상태 중 호가 깊이(`microDepth`, `microTargets`)는 저장하지 않는다. 가격이 움직인 범위만큼 항목이 쌓여, 실측으로 한 세션(20,000틱) 뒤 종목당 100~3,700개까지 커졌기 때문이다.
- 복원할 때는 저장된 현재가를 기준으로 `rebuildMicro`(새로 공개한 함수)가 호가를 다시 깐다. 이때 쓰는 난수는 체크포인트 RNG에 고정 상수를 XOR해 만든 **별도 RNG**다. 그래서 시장 RNG(`marketRng`)는 저장된 값 그대로 이어진다.
- 그 결과 다음 두 가지가 성립하며, 테스트로 검증한다.
  - 저장되는 상태(체크포인트, 시세, 분봉, 일봉, 최근 체결, 체결 강도)는 `toStoredMarket . restoreMarket` 왕복에서 정확히 같다.
  - 같은 저장본에서 복원하면 이후 결과가 항상 같다.
- 단, 복원한 시장이 원본 시장과 **똑같은 미래**를 만들지는 않는다. 호가 깊이가 달라 이후 난수 소비가 달라지기 때문이다. 처음 §10에 적었던 "복원 후 k틱 결과 동일" 기준은 이렇게 바꿨다.
- 새 시장을 만들 때는 별도 `seedMarket` 없이 기존 `initialMarket`을 쓴다.

**일자 번호 변환**:
- `absoluteDayIndex sessionNo daysAgo = 120 + sessionNo - daysAgo`
- `daysAgoAt`는 그 역변환이다.
- `closedSessionDayIndex`는 마감된 세션 n의 일봉 번호 120 + n이다.

### 4.4 `Domain.MarketAccess` (신규)

```haskell
data MarketAction = ViewMarket | ControlMarket

ownerFor :: Maybe Int -> MarketOwner
authorize :: MarketOwner -> MarketAction -> Either AccessError ()
```

- 누구나 `ViewMarket`을 할 수 있다 (시장은 요청 주체로 결정되므로 남의 시장을 지목할 방법이 없다).
- `ControlMarket`(일시정지와 재개)은 `OwnedBy`만 할 수 있고, `Guest`는 `Left GuestMarketReadOnly`를 받는다.

### 4.5 `Domain.MarketQuery` (신규)

```haskell
data CandleInterval = MinuteCandles | DailyCandles
data QueryError = UnknownInterval T.Text | InvalidStockCode T.Text
data LimitPolicy = LimitPolicy { limitDefault :: Int, limitMax :: Int }

parseInterval :: T.Text -> Either QueryError CandleInterval
clampLimit :: LimitPolicy -> Maybe Int -> Int
normalizeStockCode :: T.Text -> Either QueryError T.Text
candleLimitPolicy, tradeLimitPolicy, pulseLimitPolicy :: LimitPolicy
```

- `parseInterval`은 `1m`과 `1d`만 받는다 (대소문자 무시).
- 기본 한도와 최대 한도는 캔들 120/2000, 체결 40/500, 지표 300/3600이다.
- `normalizeStockCode`는 앞뒤 공백을 없애고 대문자로 바꾼 뒤, 영문 대문자와 숫자로 된 1~8자인지만 확인한다. 실제로 상장된 종목인지는 리포지토리 조회 결과(404)로 판단한다.

## 5. 애플리케이션 설계

### 5.1 포트 (`Application.Ports`)

4단계에서 구현한 쓰기·복원 포트는 다음과 같다.

```haskell
data MarketRepositoryPort = MarketRepositoryPort
  { repoFindMarket :: MarketOwner -> IO (Maybe MarketId)
  , repoCreateMarket :: MarketOwner -> StoredMarket -> IO MarketId
  , repoLoadMarket :: MarketId -> IO (Maybe StoredMarket)
  , repoSaveBatch :: MarketWriteBatch -> IO ()
  , repoSaveRunning :: MarketId -> Bool -> IO ()
  }
```

- `repoCreateMarket`은 **찾거나 만들기**다. 쓰기 트랜잭션 안에서 소유자의 시장을 먼저 찾고, 없을 때만 시드 데이터를 넣는다. 같은 사용자의 탭 두 개가 동시에 접속해도 시장은 1개만 생긴다. 시드 데이터(`StoredMarket`)는 지연 평가되므로, 시장이 이미 있으면 계산되지 않는다.
- `repoSaveBatch`와 `repoSaveRunning`은 그룹 커밋 writer를 거치며, **커밋이 끝난 뒤에 반환한다**.
- 조회용 함수(스냅샷, 캔들, 체결, focus, 지표, 세션)는 API 모양에 맞춰 6단계에서 추가한다.

```haskell
newtype MarketFeedPort = MarketFeedPort
  { feedPublish :: MarketWriteBatch -> IO ()
  }
```

### 5.2 `Application.MarketAccessService`

```haskell
resolveMarket :: Maybe Int -> IO MarketId
```

`repoFindMarket`로 시장을 찾고, 없으면 `seedMarket`과 `repoCreateMarket`으로 만든다. 처음 접속할 때 시장이 생긴다. 회원가입 흐름(`AuthService`)은 바꾸지 않는다.

### 5.3 `Application.MarketSimulationService`

```haskell
data MarketSimulationService = MarketSimulationService
  { bootMarket :: MarketId -> IO MarketState
  , advanceMarket :: MarketId -> MarketState -> IO MarketState
  , setRunning :: MarketId -> Bool -> MarketState -> IO MarketState
  }
```

- `advanceMarket`: `stepMarket`(세션 전환 포함) → `toWriteBatch` → `repoSaveBatch` → `feedPublish` 순서로 실행한다. 저장이 실패하면 발행하지 않고 예외를 올린다.
- `setRunning`: 체크포인트의 `running`을 저장하고 발행한다. 서버를 재시작해도 일시정지 상태가 유지된다.
- 타이밍, 스레드, 시간 측정은 모두 Infrastructure가 맡는다.

### 5.4 `Application.MarketQueryService`

모든 조회는 `MarketId`를 첫 인자로 받는다. 라우터는 `resolveMarket`로 얻은 시장 ID만 넘기므로 다른 사용자의 시장을 조회할 경로가 없다.

## 6. 인프라 설계

### 6.1 `MarketSupervisor` (5단계 완료)

```haskell
withMarketSupervisor :: SupervisorSettings -> MarketSimulationService -> MarketBroadcast -> (MarketSupervisor -> IO a) -> IO a
withActiveMarket :: MarketSupervisor -> MarketId -> IO a -> IO a
runtimePortFor :: MarketSupervisor -> MarketRuntimePort
```

- 시장마다 `ActiveMarket { 참조 수, 명령 큐, 스레드, 종료 신호, 정지 타이머 }`를 두고 `MVar (Map MarketId ActiveMarket)`로 관리한다.
- `withActiveMarket`은 시작할 때 참조 수를 1 늘리고(첫 viewer면 runner 스레드 시작), 끝날 때 1 줄인다(0이 되면 유예 타이머 시작).
- 유예 시간(`MARKET_IDLE_GRACE_SECONDS`, 기본 30초)이 지나도 참조 수가 0이면, runner에 정지 명령을 보내고 **락을 쥔 채로 runner가 끝나기를 기다린다**. 이전 runner의 정리(`forgetMarket`)가 새 runner의 부팅 결과를 지우는 경합을 막기 위해서다.
- runner는 부팅(`bootMarket`) 후 50ms 데드라인 루프를 돈다. 틱 하나가 실패하면 로그만 남기고 다음 틱에 다시 시도한다. 일시정지 상태면 명령만 기다린다.
- 틱 처리 시간 평균은 runner가 측정해서 1초마다 `publishTickCost`로 발행한다. 이 값에는 **DB 저장 시간도 포함**된다. 화면의 "ms" 지표 의미가 "시뮬레이션 계산 시간"에서 "틱 처리 전체 시간"으로 바뀐다.
- `runtimePortFor`가 일시정지와 재개를 처리한다. 활성 시장이면 runner에 명령을 보내고, 비활성 시장이면 `changeRunning`으로 DB에 바로 저장한다.
- `MARKET_AUTORUN=false`이면 runner가 부팅과 명령 처리만 하고 틱은 진행하지 않는다. 테스트에서 `advanceMarket`을 직접 호출하기 위해서다.

### 6.2 `GroupCommitWriter` (4단계 완료)

```haskell
withGroupCommitWriter :: DbHandle -> Natural -> (GroupCommitWriter -> IO a) -> IO a
submitWrite :: GroupCommitWriter -> (Connection -> IO a) -> IO a
```

- 상한이 있는 `TBQueue`에 쓰기 요청을 넣는다. writer 스레드 1개가 요청을 꺼낸다.
- **적응형 그룹 커밋**: 고정된 50ms 창을 두지 않는다. writer는 요청 1개를 기다렸다가, 그 순간 큐에 쌓여 있는 요청을 모두 꺼내 트랜잭션 1개로 커밋한다. 부하가 낮으면 지연이 최소가 되고, 부하가 높으면 앞 커밋이 도는 동안 쌓인 요청이 자연스럽게 한 그룹으로 묶인다.
- 요청의 결과는 **커밋이 성공한 뒤에만** 호출자에게 전달된다. 각 요청은 "SQL을 실행하고, 성공 시 결과를 전달할 동작"을 돌려주고, writer는 커밋 후에 그 동작을 실행한다.
- 그룹 트랜잭션이 실패하면 롤백한 뒤 요청을 하나씩 따로 다시 실행해서, 실패한 요청에만 예외를 돌려준다.
- 동기 예외만 잡고, 비동기 예외(스레드 종료 등)는 다시 던진다. writer가 멈추면 처리 중이던 요청과 큐에 남은 요청 모두 `WriterStopped` 예외로 끝낸다. 그래서 호출자가 영원히 대기하는 일은 없다.
- 큐가 차면 `submitWrite`가 블록된다. 시뮬레이터 틱이 느려지는 방식의 역압이다.

### 6.3 `MarketBroadcast` (5단계 완료)

```haskell
newMarketBroadcast :: Natural -> IO MarketBroadcast
feedPortFor :: MarketBroadcast -> MarketFeedPort
withSubscription :: MarketBroadcast -> MarketId -> Maybe T.Text -> (Subscription -> IO a) -> IO a
awaitSnapshot :: Subscription -> IO (MarketState, Bool)
awaitSignal :: Subscription -> IO SubscriptionSignal
requestFocus :: MarketBroadcast -> MarketId -> T.Text -> Maybe T.Text -> IO Bool
currentMarketState :: MarketBroadcast -> MarketId -> IO (Maybe MarketState)
```

- 시장마다 허브(`MarketHub`)를 둔다. 허브는 **최신 스냅샷**(시장 상태, 실행 여부)과 구독자 목록을 가진다.
- 발행 메시지는 `MarketWriteBatch`가 아니라 애플리케이션 포트의 `MarketUpdate`(`MarketBooted`, `MarketAdvanced 상태 델타`, `MarketRunningChanged`)다. SSE `tick` 이벤트에는 매 틱 포커스 종목의 호가가 필요한데, 배치에는 1초마다만 호가가 들어 있기 때문이다. `advanceMarket`이 저장한 **뒤에** 발행하므로 write-then-publish 규칙은 그대로다.
- 구독자마다 `dupTChan` 대신 **상한이 있는 `TBQueue`**(기본 200)를 쓴다. 큐가 차면 그 구독자에 overflow 표시를 하고, 구독자는 다음 신호로 `SignalResync`(최신 스냅샷)를 받아 `init`을 다시 보낸다.
- 스냅샷 갱신과 구독자 큐 쓰기는 같은 STM 트랜잭션에서 한다. `awaitSnapshot`은 스냅샷을 읽으면서 그때까지 쌓인 큐를 비운다. 그래서 첫 `init` 뒤에 오는 이벤트는 정확히 그 스냅샷 다음 틱부터다. 부팅 전에 구독하면 스냅샷이 생길 때까지 기다린다.
- `requestFocus`는 시장 ID와 구독자 ID가 모두 맞을 때만 적용된다.

### 6.4 SQLite 스키마 (`Infrastructure.Database.Schema`)

```sql
CREATE TABLE IF NOT EXISTS stocks (
  code TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  sector TEXT NOT NULL,
  tick_size REAL NOT NULL,
  sigma REAL NOT NULL,
  display_order INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS markets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  owner_user_id INTEGER UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  is_guest INTEGER NOT NULL DEFAULT 0 CHECK (is_guest IN (0, 1)),
  created_at TEXT NOT NULL,
  CHECK ((owner_user_id IS NULL) = (is_guest = 1))
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_markets_single_guest ON markets (is_guest) WHERE is_guest = 1;

CREATE TABLE IF NOT EXISTS market_state (
  market_id INTEGER PRIMARY KEY REFERENCES markets(id) ON DELETE CASCADE,
  session_no INTEGER NOT NULL,
  clock INTEGER NOT NULL,
  ticks INTEGER NOT NULL,
  pulse INTEGER NOT NULL,
  composite REAL NOT NULL,
  last_mean REAL NOT NULL,
  breadth_up INTEGER NOT NULL,
  breadth_down INTEGER NOT NULL,
  breadth_flat INTEGER NOT NULL,
  sectors TEXT NOT NULL,
  others TEXT NOT NULL,
  trade_id INTEGER NOT NULL,
  rng_state INTEGER NOT NULL,
  updates_in_second INTEGER NOT NULL,
  running INTEGER NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS market_sessions (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  session_no INTEGER NOT NULL,
  opened_at TEXT NOT NULL,
  closed_at TEXT,
  PRIMARY KEY (market_id, session_no)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS quotes (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  anchor REAL NOT NULL,
  last REAL NOT NULL, open REAL NOT NULL, high REAL NOT NULL, low REAL NOT NULL,
  prev_close REAL NOT NULL, volume INTEGER NOT NULL, turnover REAL NOT NULL,
  dir INTEGER NOT NULL, changed_at INTEGER NOT NULL,
  ticks INTEGER NOT NULL,
  PRIMARY KEY (market_id, stock_code)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS candles_minute (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  session_no INTEGER NOT NULL,
  t INTEGER NOT NULL,
  o REAL NOT NULL, h REAL NOT NULL, l REAL NOT NULL, c REAL NOT NULL,
  v INTEGER NOT NULL, a REAL NOT NULL,
  PRIMARY KEY (market_id, stock_code, session_no, t)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS candles_daily (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  day_index INTEGER NOT NULL,
  o REAL NOT NULL, h REAL NOT NULL, l REAL NOT NULL, c REAL NOT NULL,
  v INTEGER NOT NULL, a REAL NOT NULL,
  PRIMARY KEY (market_id, stock_code, day_index)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS trades (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  id INTEGER NOT NULL,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  session_no INTEGER NOT NULL,
  t INTEGER NOT NULL,
  price REAL NOT NULL,
  size INTEGER NOT NULL,
  side INTEGER NOT NULL,
  PRIMARY KEY (market_id, id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS idx_trades_market_code_id ON trades (market_id, stock_code, id DESC);

CREATE TABLE IF NOT EXISTS order_book_snapshots (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  ticks INTEGER NOT NULL,
  bids TEXT NOT NULL,
  asks TEXT NOT NULL,
  PRIMARY KEY (market_id, stock_code)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS trade_flows (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  stock_code TEXT NOT NULL REFERENCES stocks(code),
  buy_small INTEGER NOT NULL, buy_medium INTEGER NOT NULL,
  buy_large INTEGER NOT NULL, buy_block INTEGER NOT NULL,
  sell_small INTEGER NOT NULL, sell_medium INTEGER NOT NULL,
  sell_large INTEGER NOT NULL, sell_block INTEGER NOT NULL,
  PRIMARY KEY (market_id, stock_code)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS market_pulses (
  market_id INTEGER NOT NULL REFERENCES markets(id) ON DELETE CASCADE,
  session_no INTEGER NOT NULL,
  pulse INTEGER NOT NULL,
  clock INTEGER NOT NULL,
  composite REAL NOT NULL,
  breadth_up INTEGER NOT NULL, breadth_down INTEGER NOT NULL, breadth_flat INTEGER NOT NULL,
  updates_per_sec INTEGER NOT NULL,
  PRIMARY KEY (market_id, session_no, pulse)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS sector_means (
  market_id INTEGER NOT NULL,
  session_no INTEGER NOT NULL,
  pulse INTEGER NOT NULL,
  sector TEXT NOT NULL,
  change REAL NOT NULL,
  PRIMARY KEY (market_id, session_no, pulse, sector),
  FOREIGN KEY (market_id, session_no, pulse)
    REFERENCES market_pulses(market_id, session_no, pulse) ON DELETE CASCADE
) WITHOUT ROWID;
```

설계 메모 (4단계에서 확정):

- 종목마다 바뀌는 기준가(`anchor`)는 별도 `stock_states` 테이블 대신 `quotes` 행에 넣었다. 기준가는 시세가 바뀌는 틱에만 바뀌므로 같은 upsert로 저장된다.
- `market_sessions.day_index`는 `120 + session_no`로 계산되므로 컬럼에서 뺐다.
- `market_state.sectors`(업종 평균)와 `others`(기타 종목 벡터)는 JSON 텍스트로 저장한다. aeson은 Double을 왕복 가능한 최단 표기로 인코딩하므로 값이 정확히 복원된다 (왕복 테스트로 확인). breadth, sectors, others는 pulse 틱과 세션 전환 틱에서만 갱신하고, 나머지 스칼라 컬럼은 매 틱 갱신한다.
- 복원할 때 최근 체결은 **현재 세션**의 것만 읽는다. 종목마다 `(market_id, stock_code, id DESC)` 인덱스로 최근 40건을 가져온다.
- 일봉은 `day_index >= session_no` 조건으로 최근 120개만 읽고, `daysAgoAt`으로 상대값으로 바꾼다.

- 모든 시장 테이블의 키는 `market_id`로 시작한다. 시장 단위 조회는 항상 PK 범위 스캔이 된다.
- 체결 ID는 시장마다 따로 증가한다 (`PRIMARY KEY (market_id, id)`).
- `markets.owner_user_id`에 `ON DELETE CASCADE`를 걸어서, 사용자를 삭제하면 그 사용자의 시장 데이터도 모두 지운다. 데이터가 많은 사용자라면 삭제 트랜잭션이 길어질 수 있다 (§12).
- 게스트 시장은 부분 유니크 인덱스로 1개만 존재하도록 강제한다.
- 기존 `orders`에는 `market_id`를 추가하지 않는다. 주문은 사용자 소유이고 시장도 사용자당 1개이므로 `user_id`로 연결된다.

### 6.5 쓰기 전략

시장 배치 1개에 들어가는 쓰기는 다음과 같다.

| 시점 | 문장 |
|------|------|
| 매 틱 | `quotes` upsert (바뀐 종목만), `candles_minute` upsert (현재 분봉), `trades` insert, `market_state` update |
| pulse (1초) | 위의 쓰기에 더해 `market_pulses`와 `sector_means` insert, `order_book_snapshots`와 `trade_flows` upsert |
| 세션 전환 | 위의 쓰기에 더해 `candles_daily` insert, `market_sessions`의 `closed_at` 갱신과 새 행 insert, `quotes` 전체 upsert |

- 그룹 커밋 덕분에 활성 시장이 몇 개든 초당 트랜잭션은 20개 안팎이다. 다만 트랜잭션 하나의 행 수는 활성 시장 수에 비례해 늘어난다.
- `executeMany`와 prepared statement를 재사용한다.
- **1차 측정 결과 (2026-12-12, 4단계)**: Apple Silicon 노트북, 파일 DB, WAL, `synchronous=NORMAL`. 시장마다 스레드 1개가 실제 50ms 주기로 400틱(20초) 동안 진행했다.

  | 활성 시장 | 달성 틱 속도 (시장당) | 저장 지연 p50 | p95 | p99 | 최대 |
  |-----------|-----------------------|---------------|-----|-----|------|
  | 1 | 20.0/s | 1.5ms | 4.3ms | 7.3ms | 10.7ms |
  | 10 | 20.0/s | 5.9ms | 19.5ms | 38.6ms | 50.7ms |
  | 50 | 19.9/s | 9.5ms | 27.9ms | 49.1ms | 86.4ms |

  - 50개 시장까지 목표 틱 속도(초당 20)를 유지했다. 적응형 그룹 커밋이 부하에 따라 묶음 크기를 늘리기 때문이다.
  - 10개 이상에서는 p95가 처음 정한 기준(50ms의 30% = 15ms)을 넘는다. 하지만 저장은 그 시장의 스레드만 막고, 데드라인 스케줄러가 지연을 흡수하므로 틱 속도는 유지됐다. 판단 기준을 "커밋 시간"이 아니라 **"달성 틱 속도"**로 바꾼다.
  - 50개에서 최대 지연(86ms)은 틱 주기를 넘는다. 이런 틱은 다음 틱이 바로 이어서 실행되므로(데드라인 재설정) 순간적인 끊김으로만 나타난다.
  - 시장 생성(시드 저장)은 첫 시장이 약 28ms, 이후 약 9ms다.
- **2차 측정 결과 (2026-12-12, 8단계)**: 전체 런타임 경로(supervisor runner → 그룹 커밋 → broadcast → 구독자)로 시장마다 구독자 1개를 붙여 20초씩 측정했다. 같은 노트북(12코어), 파일 DB다. `틱 처리 ms`는 runner가 1초마다 발행하는 평균(시뮬레이션 + 저장 대기)이다.

  | 활성 시장 | 달성 틱 속도 (최소/중앙값) | 틱 처리 ms p50 | p95 | 최대 | WAL 최대 |
  |-----------|----------------------------|----------------|-----|------|----------|
  | 1 | 19.9 / 19.9 | 2.2 | 2.5 | 2.5 | 4.0MB |
  | 10 | 19.9 / 19.9 | 4.8 | 6.4 | 7.5 | 4.1MB |
  | 50 | 19.8 / 19.9 | 2.8 | 4.2 | 5.1 | 4.3MB |
  | 100 | 18.7 / 19.0 | 19.1 | 34.8 | 41.1 | 8.6MB |
  | 200 | 9.1 / 9.6 | 59.9 | 69.1 | 76.4 | 28.8MB |

  - 이 장비에서는 약 100개까지 목표 속도의 95% 이상을 유지한다. 200개에서는 모든 시장이 고르게 절반 속도로 느려졌고, 오류나 접속 거부는 없었다.
  - 200개에서 CPU 사용은 12코어 중 약 1.4코어였다. 병목은 CPU가 아니라 **SQLite 단일 writer의 행 삽입 처리량**이다(초당 배치 약 2,000개).
  - 그룹 커밋에는 고정된 창이 없다. writer는 대기 중인 요청을 모두 한 트랜잭션에 넣는 적응형 방식이므로 조정할 창 값이 없다. 큐 용량(256)은 각 시장이 동시에 요청을 하나씩만 내므로 활성 시장 256개 아래에서는 결과에 영향을 주지 않는다. 256개를 넘으면 `submitWrite`가 블록되어 자연스럽게 역압이 걸린다. 그래서 **설정은 바꾸지 않았다.**
  - WAL은 기본 자동 체크포인트(1,000페이지, 약 4MB)로 100개까지 4~9MB 안에서 유지됐다. `wal_autocheckpoint`도 바꾸지 않았다.
  - 활성 시장이 더 많이 필요해지면 다음을 별도 설계로 다룬다: 체결 행 묶음 삽입(다중 VALUES), 시장별 DB 파일 분할.
- 활성 시장 수에 상한이 없으므로, 과부하 때는 접속을 거부하지 않고 **성능이 점진적으로 떨어지게** 한다.
  - 커밋이 밀리면 `GroupCommitWriter` 큐가 차고, `submitWrite`가 블록되어 모든 시장의 틱 간격이 함께 늘어난다.
  - 시뮬레이터 루프는 `nextDeadline` 규칙에 따라 밀린 틱을 몰아서 처리하지 않고 다음 주기로 넘어간다. 시장 시계는 느려지지만 데이터 정합성은 유지된다.
  - pulse의 `ms`(틱 처리 시간)와 `updates`(초당 갱신 수)가 이 상태를 드러내는 지표다.

### 6.6 보존 정책: 모두 남기기

- 삭제 정책은 없다. 사용자 삭제로 인한 CASCADE 삭제만 있다.
- **실측 증가량 (4단계)**: WAL 체크포인트 후 DB 파일 기준으로, 시장 1개가 1초 돌 때마다 약 **7.5~8KB**씩 늘어난다.
  - 시장당 1시간이면 약 27~29MB다.
  - 한 세션(09:30~16:00, 23,400초)을 끝까지 돌면 시장당 약 180MB다.
  - 증가량의 대부분은 체결이다 (시장당 초당 약 134행, 실측).
- 시뮬레이터는 접속한 사용자가 있는 동안만 돌므로(D3), 실제 증가량은 "동시 접속 시장 수 × 접속 시간"에 비례한다.
- **크기 감시 (8단계)**: `STATS_INTERVAL_SECONDS`(기본 60초)마다 stderr에 `stats db=…MB free=…MB wal=…MB active_markets=…` 한 줄을 남긴다. DB 크기는 `page_count × page_size`, 빈 공간은 `freelist_count × page_size`, WAL은 `-wal` 파일 크기다(`Infrastructure.Database.Footprint`, `Infrastructure.Monitoring.StatsReporter`).

## 7. 시장 결정과 권한

| 요청 주체 | 시장 | 조회 | 포커스 | 일시정지·재개 |
|-----------|------|------|--------|---------------|
| 로그인 사용자 | 자기 시장 (없으면 생성) | 가능 | 자기 탭만 | 가능 |
| 비로그인 | 공용 게스트 시장 | 가능 | 자기 탭만 | 불가 (403) |

- 시장은 **세션 쿠키로만** 결정한다. URL이나 본문에 `marketId`를 받지 않으므로 다른 사용자의 시장을 지목할 수 없다.
- 로그인하거나 로그아웃하면 볼 시장이 바뀐다. 프론트는 이때 스트림을 다시 연결하고 스냅샷을 다시 받는다 (§9).
- `EventSource`는 같은 출처의 쿠키를 자동으로 보내므로 SSE도 같은 방식으로 시장을 결정한다.

## 8. API 설계

### 8.1 REST (모두 DB 조회, 쿠키로 시장 결정)

| 메서드 | 경로 | 응답 | 비고 |
|--------|------|------|------|
| GET | `/api/market/snapshot` | `{ marketId, owner, sessionNo, ticks, clock, running, composite, breadth, sectors, stocks: [{code,name,sector,tick,q,minutes}] }` | 기존 SSE `init` 이벤트를 대체한다. `ticks`가 SSE 커서가 된다 |
| GET | `/api/stocks/:code/history` | `{ code, days, minutes }` | 경로를 유지하고 출처만 DB로 바꾼다. `days`는 최근 120개, `minutes`는 현재 세션이다. `sessionId` 파라미터는 폐기한다 |
| GET | `/api/stocks/:code/candles?interval=1m&session=<n>` | `[Candle]` | 신규. 지난 세션의 분봉 조회 |
| GET | `/api/stocks/:code/candles?interval=1d&before=&limit=` | `[Candle]` | 신규. 120일 이전을 포함한 전체 일봉. `before`는 "며칠 전" 커서이고, 그보다 오래된 일봉을 최근 것부터 `limit`개 가져와 오래된 순으로 돌려준다. `t`도 "며칠 전" 값이다 |
| GET | `/api/stocks/:code/trades?before=&limit=40` | `[Trade]` | 신규. 테이프 초기 로드와 페이지 조회. `before`는 체결 ID 커서이고, 세션 경계를 넘어 최신순으로 돌려준다 |
| GET | `/api/stocks/:code/focus` | `{ code, book, flow, trades }` | 신규. 포커스를 바꿀 때 초기 상태. `book`과 `flow`는 마지막 1초 스냅샷이고, 첫 pulse 전에는 `null`이다 |
| GET | `/api/market/pulses?session=&limit=` | `[Pulse]` | 신규. 시장 지표 추이 |
| GET | `/api/market/sessions` | `[{ sessionNo, dayIndex, openedAt, closedAt }]` | 신규. 세션 목록 |
| POST | `/api/market/focus` | `{ subscriberId, code }` | 구독 필터만 바꾼다 |
| POST | `/api/market/pause`, `/resume` | `{ running }` | 소유자만 가능. 게스트는 403 |

잘못된 입력(간격, 종목 코드 형식, 정수가 아닌 파라미터)은 400, 없는 시장이나 종목은 404를 돌려준다. `limit`은 `LimitPolicy`로 잘라낸다: 캔들 기본 400·최대 2000(한 세션 390분이 한 번에 들어오도록 기본값을 120에서 400으로 올렸다), 체결 40·500, 지표 300·3600.

### 8.2 SSE `GET /api/market/stream?focus=<code>` (7단계에서 확정)

| 이벤트 | 시점 | 내용 |
|--------|------|------|
| `hello` | 구독 직후 | `{ subscriberId, ticks }`. `ticks`는 구독이 시작된 지점이다 |
| `tick` | 배치 커밋 후 | 기존 `tick` 형식에 `focused`를 더했다. `book`, `trades`, `pulse.flow`는 `focused` 종목의 것이다. `id: <ticks>` 줄이 붙는다 |
| `running` | 일시정지·재개 커밋 후 | `{ running }`. 같은 시장의 모든 탭이 받는다 |
| `session` | 세션 전환 커밋 후(해당 `tick` 바로 뒤) | `{ closedSessionNo, sessionNo }` |
| `resync` | 구독자 큐가 넘쳤거나 runner가 다시 부팅됐을 때 | `{ ticks }` |
| `unavailable` | 시장 부팅이 실패했거나 시장이 삭제됐을 때 (8단계) | `{ retryAfterMs }`. 서버는 스트림을 끝낸다. 클라이언트는 2초에서 시작해 두 배씩, 최대 30초까지 늘려 가며 다시 연결한다. `hello`를 받으면 간격을 초기화한다 |

**`since` 파라미터는 쓰지 않는다.** 클라이언트는 다음 순서로 동기화한다.

1. 스트림을 먼저 연다.
2. `hello`를 받으면 스냅샷과 포커스 뷰를 조회한다. 그동안 도착한 `tick`은 버퍼에 쌓는다.
3. 스냅샷을 적용한 뒤, 버퍼에서 `ticks`가 스냅샷보다 큰 것만 적용한다.

이 순서면 틈이 생기지 않는다. 틱은 커밋한 뒤에만 발행하므로, `hello` 뒤에 읽은 스냅샷의 `ticks`는 항상 구독 지점보다 크거나 같다. 스냅샷을 먼저 받고 `since`로 연결하는 방식은 그 사이의 틱을 재생해야 하는데, 틱 이력은 저장하지 않는다(D10). `resync`와 `session`을 받으면 2단계부터 다시 한다. `session`일 때는 일봉 캐시도 비운다.

### 8.3 변경과 폐기

| 기존 | 변경 후 |
|------|---------|
| SSE `init` | `GET /api/market/snapshot` + SSE `hello` |
| SSE `focus` | `GET /api/stocks/:code/focus` |
| `POST /api/market/focus { sessionId, code }` | `{ subscriberId, code }` |
| `POST /api/market/pause`, `/resume { sessionId }` | 본문 없음. 쿠키 사용자의 시장을 제어한다 |
| `?sessionId=` 쿼리 | 폐기 |

## 9. 프론트엔드 변경 (7단계 완료)

| 파일 | 변경 |
|------|------|
| `www/js/market-stream.js` | §8.2 동기화 순서를 구현했다. 스냅샷 결과는 기존 `onMarketInit` 포트로 보낸다. 포커스를 바꾸면 `POST /api/market/focus { subscriberId, code }`를 보낸 뒤 `/api/stocks/:code/focus`를 조회하고, 체결은 ID로 중복을 걸러 합친다. `tick`의 `focused`가 현재 포커스와 다르면 호가·체결·체결 강도를 버린다. 이전 연결이나 이전 스냅샷 요청의 응답은 세대 번호로 무시한다. 스냅샷 조회가 실패하면 1초 뒤 다시 시도한다 |
| `Infrastructure/Ports.elm` | 변경 없음. 재연결에는 기존 `connectMarketStream`을 쓴다 |
| `Infrastructure/Api.elm` | `postFocus`를 지웠다(포커스 명령은 구독자 ID를 가진 JS 계층이 보낸다). `postPause`는 본문 없이 보낸다 |
| `Application/Stocks.elm` | `sessionId` 대신 `marketControllable`(스냅샷 `owner == "user"`)과 `sessionNo`를 둔다. 일시정지는 소유자만 요청할 수 있다. 화면 상태는 낙관적으로 바꾸지 않고 SSE `running` 이벤트로만 바꾼다. 로그인·로그아웃이 성공하면 스트림을 다시 연결한다 |
| `Presentation/*` | 일시정지 버튼을 `MarketStrip.runningToggle` 하나로 합쳤다. 게스트에게는 비활성 상태로 보이고 "Pausing is only available in your own market" 라벨을 단다(8단계에서 바꿨다. "Sign in"으로 시작하는 라벨이 로그인 버튼과 접근성 이름이 겹쳤다). 시계 위에 "Day N"을 표시한다 |
| `Domain/*` | 변경 없음 |

## 10. 테스트 전략

| 수준 | 대상 | 검증 내용 |
|------|------|-----------|
| 단위 | `Domain.Simulation` | 전 종목 micro 불변식 (bid < ask, 레벨 수 = 10), 체결의 `tradeCode` 일치 |
| 단위 | `Domain.Session` | ① 마감 직전 상태에서 한 틱 진행하면 세션이 전환된다 ② 일봉이 분봉 집계와 같다 (o, h, l, c, v, a) ③ 새 `prevClose`가 직전 c와 같다 ④ 새 세션의 시계는 `openSeconds`, `sessionNo`는 +1이다 ⑤ `day_index`가 이어진다 ⑥ 같은 입력이면 같은 결과다 |
| 단위 | `Domain.MarketRecord` | `toWriteBatch` 내용 (일반, pulse, 세션 전환 틱). **저장 상태 왕복 일치**. **같은 저장본에서 결정적 복원**. 복원한 시장이 장 마감을 넘어 이어진다. 일자 번호 변환 (§4.3) |
| 단위 | `Domain.MarketAccess` | 게스트는 `ControlMarket` 불가, 소유자는 가능 |
| 단위 | `Domain.MarketQuery` | interval 파싱, limit 범위 제한, 종목 코드 정규화 |
| 통합 | `MarketRepositoryAdapter` | 시장 생성 → 배치 저장 → 복원 왕복 일치. 분봉 upsert 멱등성. **시장 간 격리**: A 시장의 배치가 B 시장 조회에 보이지 않는다. 사용자를 삭제하면 시장 데이터가 CASCADE로 지워진다. 게스트 시장은 1개만 존재한다 |
| 통합 | `GroupCommitWriter` | 요청 여러 개가 트랜잭션 1개로 커밋된다. 요청 하나가 실패해도 나머지는 성공하고 실패한 요청만 오류를 받는다 |
| 통합 | `MarketSimulationService` | 가짜 `MarketFeedPort`로 확인: 저장이 실패하면 발행하지 않는다. 재부팅 후 틱이 이어진다. 일시정지 상태가 재부팅 후에도 유지된다 |
| HTTP | `AppRouter` | `MARKET_AUTORUN=false`로 확인: ① 사용자 A·B가 서로 다른 시장 데이터를 받는다 ② 게스트는 pause에서 403을 받는다 ③ A의 pause가 B에 영향이 없다 ④ 세션 전환 후 `/api/market/sessions`와 일봉 조회에 반영된다 |
| 프론트 | Elm 테스트 | 스냅샷 JSON이 기존 `init` 디코더를 통과한다. 게스트일 때 일시정지 버튼이 비활성화된다 |
| E2E | Playwright | 게스트 화면 로드, 로그인 후 시장 전환, 같은 사용자의 두 탭이 같은 시세를 본다, 서버 재시작 후 이어짐 |

## 11. 단계별 이행 계획

각 단계가 끝날 때마다 빌드와 테스트가 통과하는 상태를 유지한다.

1. **도메인 일반화** (완료, 2026-12-12): `Trade.tradeCode`, `StockMicro`, 전 종목 micro 시뮬레이션. 기존 SessionEngine은 그대로 두고 어댑터만 포커스 종목으로 필터링한다. API 형태는 바뀌지 않는다.
   - 포커스가 뷰 개념이 되면서, 종목 활동 규칙을 포커스와 관계없이 **모든 종목에 똑같이** 적용한다. 규칙은 틱마다 30% 확률로 활동, 활동할 때 체결 1건, 블록 체결 확률 3.5%이며, `Domain.Simulation`의 `activeTickProbability`, `tradesPerActiveTick`, `blockTradeProbability` 상수로 조정한다.
   - 이전에는 포커스 종목만 매 틱 1~3건(초당 약 40건) 체결했다. 지금은 모든 종목이 초당 약 6건씩 체결하므로, 포커스 종목의 테이프 속도와 가격 변동이 다른 종목과 같은 수준으로 줄었다.
   - 포커스를 바꾸면 테이프를 비우지 않고, 그 종목에 쌓여 있던 체결을 바로 보여준다.
   - 이 설정에서 체결은 시장 1개당 초당 약 130건이다. "모두 남기기" 정책에서 DB 크기를 결정하는 주요 요인이다.
2. **세션 전환** (완료, 2026-12-12): `Domain.Session`과 `stepMarket` 통합, 단위 테스트. 메모리 시장에서도 16:00이 되면 다음 세션으로 넘어간다.
   - SSE 처리: 세션이 바뀌는 틱에는 `tick` 이벤트 바로 뒤에 `init` 이벤트를 한 번 더 보낸다. 프론트는 `init`을 받으면 종목, 시세, 이력을 다시 맞추므로 프론트를 고치지 않아도 된다. 5단계에서 §8.2의 `session` 이벤트로 바꾼다.
3. **순수 영속 모델** (완료, 2026-12-12): `Domain.MarketRecord`, `Domain.MarketAccess`, `Domain.MarketQuery`와 단위 테스트 12개. 복원 기준을 바꾼 이유는 §4.3에 적었다.
4. **스키마, 리포지토리, 그룹 커밋** (완료, 2026-12-12): `Schema`, `MarketRepositoryAdapter`, `GroupCommitWriter`와 통합 테스트 9개. 쓰기 성능 1차 측정 결과는 §6.5와 §6.6에 있다. 조회용 리포지토리 함수는 6단계에서 추가한다.
5. **사용자별 시장 런타임** (완료, 2026-12-12): `MarketAccessService`, `MarketSimulationService`, `MarketControlService`(권한 판정 후 runtime 포트 호출), `MarketSupervisor`, `MarketBroadcast`를 만들고 `SessionEngine`을 삭제했다. 테스트 8개를 추가했고, 실제 서버에서 시나리오 4개(탭 공유, 게스트 403, 사용자 시장 격리·일시정지, 재시작 후 이어짐)를 확인했다.
   - 7단계 전까지 프론트 호환을 위해 다음을 유지한다.
     - SSE `init`의 `sessionId`에는 구독자 ID를 넣는다.
     - `POST /api/market/focus`는 `{ sessionId, code }`를 그대로 받는다.
     - pause와 resume은 본문을 무시하고 쿠키로 시장을 정한다.
   - `/api/stocks/:code/history`는 임시로 요청자 시장의 메모리 상태를 읽고, 시장이 비활성이면 기준 데이터를 돌려준다. 6단계에서 DB 조회로 바꾼다.
   - 새 환경 변수는 `DB_PATH`, `MARKET_AUTORUN`, `MARKET_IDLE_GRACE_SECONDS`다.
6. **조회 API** (완료, 2026-12-12): snapshot, candles, trades, focus, pulses, sessions를 만들고, `/history`의 데이터 출처를 DB로 바꿨다.
   - 계층 구성은 다음과 같다.
     - 도메인 `MarketQuery`: 입력 검증과 읽기 모델.
     - `MarketQueryPort`.
     - `MarketQueryService`: 검증한 뒤 포트를 호출하고, 결과가 없으면 404로 바꾼다.
     - `MarketQueryAdapter`: 조회 하나를 읽기 트랜잭션 하나로 처리한다.
     - `MarketRows`: 시장 복원과 조회가 같이 쓰는 행 디코딩.
   - 테스트 11개를 추가했다(도메인 2, SQLite 7, HTTP 2). 세션 전환 뒤 지난 세션의 분봉과 마감 일봉을 조회하는 경우도 포함한다.
   - §8.2의 SSE 프로토콜 변경(`hello`, `session`, `resync`, `since`)은 프론트엔드와 함께 바꿔야 하므로 7단계로 넘긴다.
7. **프론트 전환** (완료, 2026-12-12): §8.2의 SSE 프로토콜과 §9의 프론트 변경을 끝냈다. `init`과 `focus` SSE 이벤트, `JsonCodec`의 관련 인코더는 지웠다.
   - Elm 테스트 3개를 추가했다(소유자만 일시정지, 로그인·로그아웃 후 재연결, 포커스 효과). 전체 16개가 통과한다.
   - 헤드리스 Chromium(CDP)으로 실제 화면을 확인했다.
     - 게스트: 시세 갱신, 일시정지 비활성.
     - 종목 전환: 포커스 POST 후 focus 조회.
     - 가입 후 자기 시장: 일시정지하면 시계가 멈추고, 재개하면 다시 흐른다.
     - JS 예외와 콘솔 오류는 없었다.
   - `session` 이벤트 경로는 실제 세션 마감까지 약 20분이 걸려 브라우저로 확인하지 못했다. `resync`와 같은 재동기화 함수를 쓴다.
8. **운영 다듬기** (완료, 2026-12-12)
   - **runner 실패 처리**:
     - 허브 상태를 "대기 / 동작 중 / 닫힘"으로 나눴다. 부팅에 실패했거나 시장이 삭제된 runner는 허브를 닫고, 구독자는 `unavailable`을 받는다.
     - 저장 포트는 `SaveOutcome`(`BatchSaved | MarketMissing`)를 돌려준다. `market_state` 갱신 행 수가 0이면 "시장 없음"이다. runner는 이 값을 받으면 한 번만 로그를 남기고 멈춘다.
     - 이미 끝난 runner의 항목은 다음 접속 때 새 runner로 바꾼다.
   - **부하 측정**: §6.5 2차 측정. 설정 변경은 없다.
   - **크기 감시**: §6.6.
   - **README 갱신**: API, 설정, 운영 항목.
   - **lint**: 전체 백엔드에 `hlint`를 적용했다(1~7단계에서 빠져 있었다). 프로젝트 규칙인 `if` 대신 `case`/가드, `fromMaybe` 등 18건을 고쳐 0건이 됐다.
   - **7단계 회귀 수정**: 7단계에서 루트 Playwright e2e(`tests/browser`)와 통합 테스트(`tests/integration`)를 새 프로토콜에 맞추지 않았다. 두 테스트를 고치는 과정에서, 7단계 수정 때 모바일 상세 화면의 "Back" 버튼과 제목이 함께 지워진 것을 발견해 복구했다.
     - e2e 픽스처 서버는 `hello`/snapshot/focus/403을 흉내 낸다.
     - 통합 테스트는 다음을 검증한다: 게스트 일시정지 비활성, 가입 후 자기 시장 일시정지(다른 탭의 게스트 시장은 계속 진행), 계정 삭제 뒤 서버 로그에 `tick failed`가 없음.
   - **테스트**: 백엔드 67개, Elm 16개, Playwright 3개 뷰포트, 통합 1개가 통과한다.

## 12. 위험과 대응

| 위험 | 영향 | 대응 |
|------|------|------|
| 활성 시장 증가로 커밋 1회의 행 수 증가 (상한 없음) | 모든 시장의 틱 지연 | 그룹 커밋 창 조정과 점진적 성능 저하 (§6.5). 측정 결과를 문서에 기록하고, 지연이 문제가 되면 별도 설계로 다룬다 |
| 전 종목 micro 시뮬레이션 × 활성 시장 수 | CPU 증가 | 유휴 시장 정지 (D3). pulse의 `ms` 지표로 감시한다 |
| 보존 정책이 "모두 남기기"라 DB가 계속 커짐 | 디스크 사용, WAL 체크포인트 비용 | 틱 이력 미저장 (D10). 크기 감시. 필요해지면 세션 단위 아카이빙을 별도 설계로 다룬다 |
| 호가 깊이 맵이 가격이 움직인 범위만큼 계속 커짐 (실측: 한 세션 뒤 종목당 최대 약 3,700개) | 시장마다 메모리가 늘어남. 사용자별 시장이 동시에 많이 돌면 더 커진다 | 기존 시뮬레이터부터 있던 성질이다. 복원 시에는 초기화된다. 필요하면 현재가 ± N틱 밖의 항목을 정리하는 규칙을 별도 단계로 추가한다 |
| 시장 부팅 실패 (DB 오류 등) | 그 시장을 보는 탭이 데이터를 받지 못한다 | **해결 (8단계)**: 허브를 닫아 `unavailable`을 보내고, 클라이언트는 백오프로 다시 연결한다. 다음 접속은 새 runner를 띄운다 |
| 계정을 삭제한 직후 그 사용자 시장의 runner가 계속 돈다 | 남은 틱 저장이 실패하고 매 틱 로그가 남는다 | **해결 (8단계)**: 저장 결과가 `MarketMissing`이면 runner를 멈추고 구독자에게 `unavailable`을 보낸다 |
| 활성 시장이 약 100개를 넘으면 SQLite 단일 writer가 병목이 된다 | 모든 시장의 틱 속도가 고르게 떨어진다 (200개에서 절반) | 점진적 저하로 받아들인다(§6.5). 필요해지면 체결 묶음 삽입이나 시장별 DB 분할을 별도 설계로 다룬다 |
| 사용자 삭제 시 CASCADE 대량 삭제 | 삭제 요청 지연, 다른 쓰기 블록 | 측정 후 필요하면 시장을 `deleted` 표시만 하고 나중에 배치로 정리하는 방식으로 바꾼다 |
| 그룹 커밋 중 한 시장의 오류 | 다른 시장의 커밋 실패 | 롤백 후 개별 재실행 (§6.2) |
| 기존 동작 변화 (탭별 시장 → 사용자별 시장, 게스트 일시정지 불가) | 사용자 체감 변화 | 문서와 릴리스 노트에 적는다 |

## 13. 미결 사항

없음. 모든 항목을 §0에서 확정했다.
