# haskell-agent 설계: Claude·Codex·Antigravity 인증과 간단한 에이전트 채팅

## 1. 목표와 범위

OCaml로 작성한 `ocaml-agent`를 Haskell(GHC 9.10.3)로 옮긴다. `ocaml-agent`는 `gpui-agent`(Rust)의 **구독 계정 인증**과 **스트리밍 대화** 중 Claude, ChatGPT/Codex, Antigravity 부분을 옮긴 것이고, 이 문서는 그 설계를 Haskell 기준으로 다시 적은 것이다. 결과물은 터미널 UI 애플리케이션 하나다.

### 포함

| 기능 | Claude | Codex | Antigravity |
| --- | --- | --- | --- |
| 로그인 | `claude auth login` 출력에서 OAuth URL 추출 → 브라우저 열기 | `codex app-server` JSON-RPC `account/login/start` (브라우저 / 디바이스 코드) | `agy acp` ACP `authenticate`(`oauth-personal`). 런타임이 브라우저를 직접 연다 |
| 상태 | `claude auth status --json` | `account/read` | `session/list` (`-32000`이면 로그아웃 상태) |
| 로그아웃 | `claude auth logout` | `account/logout` | `logout` |
| 모델 목록 | 고정 별칭 `sonnet`·`opus`·`haiku` | `model/list` (커서 페이지네이션) | `session/new` 응답의 `models.availableModels` (조회 후 `session/close`) |
| 채팅 턴 | `claude -p --output-format stream-json …` | `thread/start` → `turn/start` | `session/new` → (`session/set_model`) → `session/prompt` |
| 대화 이어가기 | `--resume <session_id>` | `thread/resume` | `session/resume` |
| 도구 승인 | `control_request`/`can_use_tool` → TUI 대화상자 | `item/commandExecution/requestApproval` 등 → TUI 대화상자 | `session/request_permission` → TUI 대화상자 |

### 제외

Antigravity 권한 모드(`session/set_mode`)·디바이스 코드 로그인, HTTP/MCP 서버, 내구성 잡 큐, SQLite 대화 이력, 지침(AGENTS.md)·스킬·플러그인, MCP 서버 주입과 MCP OAuth, 첨부 파일·이미지, Codex 실시간 steering, 사용량 집계, 데스크톱/웹 UI, Windows 지원.
설계는 이후 이 기능들을 **어댑터 추가**로 붙일 수 있도록 포트 경계를 남긴다.

## 2. 핵심 결정

| # | 결정 | 근거 |
| --- | --- | --- |
| D1 | **네이티브 CLI를 자식 프로세스로 구동**한다. OAuth·토큰 갱신·API 호출을 직접 구현하지 않는다. | 구독 인증은 각 제공자 CLI만 공식 지원하며 토큰 형식·갱신 정책을 소유하지 않아도 된다. |
| D2 | 제공자별 **격리 프로필**: `CLAUDE_CONFIG_DIR` / `CODEX_HOME` / `agy acp --gemini-dir`을 `~/.haskell-agent/<provider>`(권한 0700)로 지정한다. | 사용자의 기존 CLI 프로필과 `ocaml-agent` 프로필을 건드리지 않는다. |
| D3 | 자식 환경에서 API 키 계열 변수를 **제거**한다 (`ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, `OPENAI_API_KEY`, `CODEX_API_KEY`, `GEMINI_API_KEY` 등). | 구독 계정이 아닌 경로로 새는 것을 막는다. |
| D4 | 동시성은 **GHC 경량 스레드**(`async`, `stm`)를 쓴다. 자원 수명은 `Infrastructure.Scope`로 묶고, 취소는 비동기 예외로 전달한다. CPU 병렬성은 스파크(`parallel`)와 별도 스레드로 나눈다(4.6). | stdout/stderr 동시 읽기, 취소 시 자식 종료, 타임아웃(`System.Timeout`)을 콜백 없이 표현한다. 승인 요청에 대한 사용자 응답은 블로킹 호출로 모델링한다. |
| D5 | JSON은 `aeson`, 터미널 UI는 `vty`(순수 이미지·키 타입)와 `vty-crossplatform`(입출력), 테스트는 `tasty`. 명령줄 인터페이스는 두지 않는다. | `vty`가 raw 모드·대체 화면·붙여넣기 모드·키 해석·크기 변경 이벤트를 맡는다. |
| D6 | 프로토콜 인코딩/디코딩은 **I/O 없는 순수 모듈**로 분리한다. | 녹화된 JSONL 픽스처만으로 프로토콜을 단위 테스트할 수 있다. |
| D7 | 오류는 예외 대신 `Either Error a`로 경계를 넘긴다. 비동기 예외(취소·타임아웃)만 예외로 전파한다. | 명시적 오류 처리 규칙. 어댑터 내부에서만 `ExceptT Error IO`로 합성한다. |
| D8 | 소스에 주석을 쓰지 않고 모든 모듈에 export 목록을 둔다. | 원본 규칙과 동일. `-Wmissing-export-lists` + `-Werror`와 아키텍처 테스트가 강제한다. |
| D9 | 문자열은 `Text`, 와이어 바이트는 `ByteString`, 파일 경로는 `FilePath`. `StrictData`를 전역으로 켠다. | 길이 상한은 UTF-8 바이트 기준으로 검사한다. 스트리밍 상태에 thunk가 쌓이지 않게 한다. |
| D10 | 레코드는 `DuplicateRecordFields` + `NoFieldSelectors` + `OverloadedRecordDot`로 쓴다. | `id`·`text`·`sessionId` 같은 필드 이름을 여러 타입에서 쓰고 `value.field`로 접근한다. |

## 3. 저장소 구조

cabal **워크스페이스**다. 바운디드 컨텍스트와 계층마다 cabal 패키지를 하나씩 두고 `cabal.project`가 묶는다. 각 패키지의 `build-depends`가 계층 경계이고, 이 경계는 `tests/architecture`가 강제한다. 패키지 이름은 `haskell-agent-<디렉터리>`이고 조합 루트만 `haskell-agent`다.

처음에는 패키지 하나에 내부 라이브러리 8개를 뒀다. 그 구성에서는 빈 빌드 디렉터리에서 `cabal test all`을 돌리면 아직 등록되지 않은 형제 라이브러리 때문에 테스트 스위트 설정이 실패했다(`Failed to find the installed unit … in package database stack`, cabal 3.16). 패키지를 나눈 뒤에는 같은 명령이 한 번에 통과한다.

```
haskell-agent/
├── cabal.project                ; 구성원: packages/*, tests/architecture, bench. -Werror, tests: True
├── cabal.project.freeze         ; 의존성 버전 고정
├── Makefile
├── fourmolu.yaml, .hlint.yaml   ; 포맷·린트 설정
├── docs/design.md
├── scripts/                     ; run.sh, release.sh
├── tests/architecture/          ; 패키지 haskell-agent-architecture: 워크스페이스·의존성 방향·순수성·주석 금지 규칙 검사
├── bench/                       ; 패키지 haskell-agent-bench: 성능 측정(make bench)
└── packages/
    ├── kernel/                  ; 공유 커널. 의존성: 없음
    │   └── src/Kernel/          Provider Error ToolActivity VerificationActivity Event
    ├── identity/                ; 바운디드 컨텍스트 "계정". 의존성: kernel
    │   └── src/Identity/        AuthStatus LoginPolicy Model SignIn(상태 머신)
    ├── chat/                    ; 바운디드 컨텍스트 "대화". 의존성: kernel
    │   └── src/Chat/            Prompt Interaction Completion Conversation Turn(상태 머신)
    │                            ClaudePermissionMode CodexPolicy AntigravityMode
    ├── reasoning/               ; 바운디드 컨텍스트 "검증"(14절). 의존성: kernel
    │   └── src/Reasoning/       Claim Statement Proof Draft Request Inquiry Library
    │                            Diagnostic Report Verdict Policy Verification(상태 머신)
    ├── protocol/                ; 순수 와이어 코덱 + 제공자별 순수 상태 머신
    │   └── src/Protocol/        JsonLine JsonAccess QuestionCodec AuthorizationUrl
    │                            RuntimeEnvironment ClaudeProtocol CodexProtocol
    │                            ClaudeTurn CodexTurn CodexRpc Machine(공용 입력·명령·요구 타입)
    │                            AntigravityProtocol AntigravityTurn
    │                            ExecutablePath HistoryLog SystemPromptFile WorkPath(파일·경로의 순수 계산)
    ├── application/             ; DCI: 역할과 컨텍스트. 의존성: kernel identity chat
    │   └── src/Application/     Roles/{Operator,AccountKeeper,Agent,Authorizer,Shell,Navigator,Chronicle}
    │                            Contexts/{SignIn,ManageAccount,TakeTurn,RunCommand,ChangeDirectory,KeepHistory}
    │                            Operation(작업 수명주기 상태 머신)
    │                            Settings(인자·환경 변수 → 실행 설정, 순수)
    ├── infrastructure/          ; 부수효과 어댑터 = 상태 머신 해석기
    │   ├── src/Infrastructure/  Scope Operation Profile Executable Process LineChannel
    │   │                        JsonConnection Rpc RuntimeContext Parallel SignInDriver TurnDriver
    │   │                        WorkDirectory Shell
    │   │                        ClaudeCli ClaudeAccount ClaudeChat
    │   │                        CodexConnection CodexAccount CodexChat
    │   │                        AntigravityConnection AntigravityAccount AntigravityChat
    │   │                        SystemBrowser
    │   └── fake/Main.hs         ; 테스트용 가짜 런타임(scope: private 실행 파일)
    ├── presentation/            ; 순수 TUI (Elm 방식 model/update/view)
    │   └── src/Presentation/    App(진입점) Model Input Execute Dialog Checks
    │                            View Layout Command Editor Transcript Render
    │                            Approval ToolNames AppInfo
    ├── testkit/                 ; 테스트 전용 도우미. 의존성: kernel tasty-hunit. 제품 패키지는 의존하지 않는다
    │   └── src/Testkit.hs       ok errorMessage checkError
    └── main/                    ; 조합 루트. 유일한 공개 실행 파일
        └── app/                 Main.hs Terminal.hs
```

### 의존성 방향

```
                    main (app, 부수효과: IO·스레드·터미널)
                   ╱        │          ╲
       infrastructure   presentation    application
        │      │  ╲          │         ╱
        │  protocol ╲        │        ╱
        │      │     ╲       │       ╱
        └──────┴──▶ identity   chat ◀─┘      (서로 모름: 낮은 결합)
                         ╲    ╱
                         kernel
```

- 화살표는 모두 안쪽(`kernel`)을 향한다. `identity`와 `chat`은 서로 의존하지 않는다.
- `kernel`·`identity`·`chat`·`reasoning`·`protocol`·`application`·`presentation`은 `async`·`stm`·`process`·`unix`·`directory`·`vty-crossplatform`·`vty-unix`·`infrastructure`에 의존하지 않는다. 패키지마다 허용된 의존성 목록이 있고, 목록에 없는 패키지를 추가하면 테스트가 실패한다.
- 같은 순수 라이브러리들의 소스에는 `IO`·`IORef`·`MVar`·`TVar`·`STM`·`ST`·`STRef`·`unsafePerformIO`·`unsafeDupablePerformIO`·`unsafeInterleaveIO`·`unsafeCoerce`·`trace`가 나오지 않는다.
- 공개 실행 파일은 `packages/main`의 `haskell-agent` 하나뿐이고, 라이브러리가 없는 패키지도 `main` 하나뿐이다. 가짜 런타임은 `scope: private`이다.
- [`tests/architecture`](../tests/architecture/Main.hs)가 위 규칙을 `cabal.project`, 각 패키지 `.cabal`의 `build-depends`, 소스 스캔으로 검사한다. 작업 디렉터리에서 위로 올라가며 `cabal.project`를 찾으므로 어느 패키지 디렉터리에서 실행해도 된다.

## 4. 설계 원칙: DDD · DCI · 함수형 · ADT 상태 머신

### 4.1 도메인 주도 설계 (DDD)

| 바운디드 컨텍스트 | 라이브러리 | 유비쿼터스 언어 | 애그리거트/값 객체 |
| --- | --- | --- | --- |
| 공유 커널 | `kernel` | 제공자, 오류, 도구 활동, 에이전트 이벤트 | `Provider`, `Error`, `Event`, `ToolActivity` |
| 계정 | `identity` | 로그인, 인증 상태, 링크 제시, 검증 | `AuthStatus`, `Model`, **`SignIn`** |
| 대화 | `chat` | 프롬프트, 턴, 승인 요청, 대화 이어가기 | **`Conversation`**(애그리거트 루트, 생성자 비공개), `Prompt`, `Interaction`, **`Turn`** |

- 도메인 불변식은 생성·전이 함수 안에 있다: `Prompt.validate`, `Interaction.validateQuestions`, `LoginPolicy.validate`, `SignIn.accept`(로그인 완료 후 미인증이면 `LoginFailed`), `SignIn.resume`(이미 인증된 계정은 로그인 흐름을 건너뜀), `SignIn.conclude`(끝나지 않은 흐름은 실패로 확정), `AuthStatus.requireSignedIn`(턴 시작 전 인증 요구).
- 로그인 정책(`LoginPolicy.validate`)은 `SignIn` 컨텍스트 한 곳에서만 검사한다. 어댑터(`*Account`)는 정책을 다시 판단하지 않는다.
- 프로토콜(와이어 형식)은 도메인 바깥 `protocol`이 맡는 **부패 방지 계층(ACL)** 이다. 제공자 JSON은 여기서 도메인 신호로 번역된다.

### 4.2 DCI (Data · Context · Interaction)

- **Data**: `identity`·`chat`의 불변 값. 행위 없이 데이터와 불변식만 가진다.
- **Role**: `Application.Roles.*`의 함수 레코드. 모나드 `m`에 다형이라 누가 어떤 효과로 그 역할을 연기하는지 모른다.

  | 역할 | 책임 | 연기자(조합 루트가 `m = IO`로 주입) |
  | --- | --- | --- |
  | `AccountKeeper m` | 로그인·상태·로그아웃·모델 목록 | `ClaudeAccount`, `CodexAccount`, `AntigravityAccount` |
  | `Agent m` | 프롬프트에 답하며 이벤트를 흘리고 결정을 묻는다 | `ClaudeChat`, `CodexChat`, `AntigravityChat` |
  | `Operator m` | 이벤트를 보고(`emit`), 승인 요청에 답한다(`respond`) | TUI 세션(`main`) |
  | `Authorizer m` | 인증 링크를 사용자 브라우저로 연다 | `SystemBrowser` |

- **Context**: `Application.Contexts.*`. 유스케이스마다 역할들의 협력을 기술하고 `Monad m`만 요구한다.

  | 컨텍스트 | 협력 |
  | --- | --- |
  | `SignIn.run keeper authorizer deviceCode openBrowser emit` | Keeper가 정책을 통과 → 로그인하며 링크를 내면 Authorizer가 표시·열기(실패 시 `Status` 안내만 추가하고 로그인은 계속) → `SignIn.accept`로 결과 검증 |
  | `ManageAccount` | Keeper에게 상태·로그아웃·모델 목록 위임 |
  | `TakeTurn.run agent operator conversation text` | Conversation이 프롬프트를 작성 → `Prompt.validate` → Agent가 Operator와 협력하며 답 → Conversation이 턴을 기억. 잘못된 입력은 런타임을 시작하지 않는다 |

### 4.3 함수형 프로그래밍

- 순수 계층의 함수에는 `IO`가 없다. OCaml 원본은 "의존 패키지와 소스 스캔"으로 순수성을 지켰지만, Haskell에서는 타입이 먼저 강제하고 아키텍처 테스트가 한 번 더 확인한다.
- `application`은 효과를 쓰되 구체 모나드를 모른다(`Monad m =>`). 테스트는 `IORef`로 호출을 기록하는 `IO` 레코드를 주입한다.
- 오류는 `Either Error a`이고 `Either` 모나드의 `do`로 합성한다(원본의 `Result_syntax` 모듈은 필요 없어졌다).
- 부수효과(프로세스·파이프·잠금·시계·터미널)는 `infrastructure`와 `main`에만 있다. 이 계층은 **명령을 해석**할 뿐 결정을 내리지 않는다.

### 4.4 ADT 상태 머신과 순수 전이 함수

모든 장기 실행 흐름은 같은 모양을 따른다.

```haskell
data State   -- 가능한 단계만 표현
data Input   -- 바깥에서 들어오는 사실
data Command -- 해석기가 실행할 부수효과 기술
step :: State -> Input -> (State, [Command])  -- 순수
need :: State -> Need                          -- 다음에 필요한 입력
```

| 머신 | 위치 | 상태 | 입력 → 명령 |
| --- | --- | --- | --- |
| `Identity.SignIn` | identity | `AwaitingLink` → `LinkShown` → `Verifying` → `SignedIn` \| `Failed` | `LinkOffered`(같은 URL은 무시) · `RuntimeSucceeded` · `StatusRead` · `Broke` → `[Event]` |
| `Chat.Turn` | chat | `Streaming{sessionId, chunks, streamed}` → `Completed` \| `Failed` | `SessionOpened` · `TextStreamed` · `ToolReported` · `Finished{summary}` · `Broke` → `[Event]` |
| `Protocol.ClaudeTurn` | protocol | `Initializing{held}` → `Conversing Turn` ⇄ `Deciding{resume}` → `Closing` → `Halted` | `Received json` · `Decided response` · `Exited` → `Send` · `Emit` · `CloseInput` |
| `Protocol.CodexTurn` | protocol | `CheckingAccount` → `OpeningThread` → `StartingTurn` → `Following` ⇄ `Deciding` → `Halted` | `Received json` · `Decided response` → `Send` · `Emit` |
| `Protocol.AntigravityTurn` | protocol | `OpeningSession` → (`SelectingModel`) → `Prompting` ⇄ `Deciding` → `Halted` | `Received json` · `Decided response` → `Send` · `Emit` |
| `Application.Operation` | application | `Idle` → `Running{cancel}` ⇄ `Asking{cancel, answer}` → `Idle` | `Started` · `Asked` · `Answered` · `Cancelled` · `Finished` → `None` \| `Cancel` \| `Answer` |
| `Presentation.App` | presentation | `Phase = Idle \| Working{activity, pending}`, `Reply = Silent \| Streaming \| Interrupted` | `Message` → `[Action]` |

- 제공자 머신은 도메인 `Chat.Turn`을 **내장**하고 와이어 메시지를 도메인 신호로 번역한다(Claude: 초기화 전 메시지 보류 후 재생, Codex: JSON-RPC 응답 상관관계와 알림 보류는 순수 `CodexRpc` 값으로).
- 해석기(`ClaudeChat`·`CodexChat`·`AntigravityChat`)는 공용 `TurnDriver.run` 루프 하나를 돈다: 명령 실행 → `need`에 따라 한 줄 읽기 / `Operator.respond` 호출 / 프로세스 종료 대기 → `step`. 판단 로직은 하나도 없다.
- 로그인 해석기(`*Account`)는 공용 `SignInDriver.advance`(전이 + 이벤트 방출)로 `Identity.SignIn`을 돌린다.
- 조합 루트(`main`)의 취소·승인 응답 슬롯은 `Application.Operation` 값 하나로 표현한다. `main`은 `MVar`를 매개변수로 넣어 `step`을 호출하고, 반환된 `Release`에 담긴 `MVar`만 채운다. 가변 상태는 이 `IORef` 하나뿐이고 UI 스레드와 작업 스레드가 원자적으로 갱신한다.
- "작업 없이 열린 대화상자"처럼 **불가능한 상태**는 ADT로 표현할 수 없게 했다.
- `Presentation.App`의 전이 함수는 책임별 모듈로 나뉜다. 의존은 한 방향이다: `Model`(타입과 기본 연산) ← `Dialog`·`Checks` ← `Execute` ← `Input` ← `App`(`start`·`update`). 바깥(`View`, 조합 루트, 테스트)은 타입을 다시 내보내는 `App`만 가져온다.

### 4.5 도메인 모델 시그니처 (요약)

```haskell
-- kernel
data Provider = Claude | Codex | Antigravity      -- ofText는 별칭 chatgpt(Codex), agy(Antigravity)도 받는다
data Error = RuntimeNotFound Text | SignedOut Provider | ... ; toMessage :: Error -> Text
data Event = Authorization {url, code} | Session Text | Text Text | Tool ToolActivity | Status Text

-- identity
data AuthStatus = AuthStatus {authenticated :: Bool, account :: Maybe Text, authMethod :: Maybe Text}
data SignIn = AwaitingLink | LinkShown {url, code} | Verifying | SignedIn AuthStatus | Failed Error
step   :: SignIn -> Signal -> (SignIn, [Event])
accept :: AuthStatus -> Either Error AuthStatus

-- chat
data Conversation                                  -- 애그리거트 루트, 생성자 비공개
start  :: Maybe Text -> Provider -> Prompt.Options -> Conversation
prompt :: Conversation -> Text -> Prompt
record :: Conversation -> Text -> Completion -> Conversation
data Turn = Streaming {..} | Completed Completion | Failed Error
step   :: Turn -> Signal -> (Turn, [Event])
```

### 4.6 동시성과 병렬성

이 앱의 시간은 대부분 **자식 프로세스 I/O 대기**에 쓰인다. 측정(`make bench`)으로 확인한 병목만 다음 세 가지로 나눠 다룬다.

| 종류 | 도구 | 적용 위치 |
| --- | --- | --- |
| 알고리즘 | `Text` 슬라이스 줄바꿈 `Presentation.Transcript` | 줄바꿈·폭 계산은 `[Char]`로 풀지 않고 UTF-8 바이트 오프셋(`Data.Text.Unsafe`의 `iter`/`takeWord8`)으로 한 번 훑는다. 각 행은 원본 `Text`를 복사 없이 가리키는 슬라이스이고, 제어 문자가 없는 줄은 정리 단계에서 복사하지 않는다 |
| 알고리즘 | 순수 캐시 `Presentation.Layout` | 블록별 줄바꿈 결과·높이·전체 줄 수를 불변 값으로 보관한다. 스트리밍 델타는 어시스턴트 답변의 **마지막 논리 줄만** 다시 강조·줄바꿈하고, 4 KiB를 넘는 줄은 **마지막 행만** 다시 감싼다(탐욕적 줄바꿈은 확정된 행이 바뀌지 않으므로 전체를 다시 그린 결과와 같다. 색까지 비교하는 QuickCheck 동등성 테스트 2,000건 + 긴 줄 200건으로 검증). 스크롤 한계는 O(1)이다 |
| I/O 동시성 | GHC 경량 스레드 | 시작 시 세 제공자의 상태 확인을 `mapConcurrently_`로 동시에 실행. 프로세스 stdout/stderr 읽기는 스코프에 묶인 스레드 |
| CPU 병렬성 | `Infrastructure.Parallel` | ① **JSON 디코딩 파이프라인**: `JsonConnection`이 64 KiB 이상 줄을 별도 스레드에서 `force`까지 디코딩하고, 대기 동작을 FIFO 큐(용량 64)에 넣는다. 여러 줄이 병렬로 디코딩되지만 소비 순서는 보존된다. ② **리사이즈 재배치**: `Layout.resize`에 스파크 기반 병렬 `map`(`parListChunk`)을 주입한다 |

- 병렬로 실행되는 작업(`JsonLine.decode`, `Transcript.entryLines`)은 모두 **순수 함수**라서 데이터 경쟁이 없다.
- 순수 계층은 병렬성을 모른다. `Layout.Map`은 `newtype Map = Map (forall a b. (a -> b) -> [a] -> [b])` 전략 값이고, 기본값은 `map`이다. `Parallel.map`이 순수 함수(스파크)라서 `unsafePerformIO` 없이 조합 루트가 주입한다.
- 워커 수는 `min 8 (프로세서 수 - 1)`이다. `HASKELL_AGENT_DOMAINS=0`이면 순차 실행한다. 실행 파일은 `-threaded "-with-rtsopts=-N4 -A1m"`으로 빌드한다. 캐퍼빌리티를 4개로 제한하고 캐퍼빌리티마다 1 MiB 할당 영역을 두어 유휴 메모리를 낮춘다. 12코어 기준 유휴 RSS는 `-N -A16m`의 227 MB에서 27 MB로 줄어든다. 대신 마이너 GC가 잦아지고, 병렬 작업은 워커 수와 무관하게 캐퍼빌리티 4개 안에서 실행된다.
- 작은 입력(32개 이하 목록, 64 KiB 미만 줄)은 호출한 스레드에서 바로 처리한다. 병렬 `map`은 워커당 4개 청크(최소 32개 항목)로 나눠 항목 길이가 고르지 않아도 워커 부하가 치우치지 않게 한다.
- 지연 평가 때문에 병렬 작업은 결과를 명시적으로 평가한다: 디코딩은 `force`, 재배치는 `rseq`(블록의 필드가 엄격하고 높이 계산이 줄 목록의 뼈대를 강제한다).

측정 결과(Apple Silicon 12코어, 워커 8개, `make bench`). "기준"은 캐시·병렬화 없는 구현이다.

| 항목 | 기준 | 최적화 |
| --- | --- | --- |
| 스크롤 한계 계산(항목 2,000개) | 12 ms | < 0.01 ms (O(1)) |
| 스트리밍 델타 3,000개 + 화면 창 계산 | 320 ms | 10 ms (×32) |
| 리사이즈 재배치(항목 2,000개) | 12 ms | 2 ms (×6) |
| 4 MiB JSON 줄 16개 디코딩 | 230 ms | 41–47 ms (×5) |
| 8 MiB 줄 디코딩 중 1 ms 타이머의 최대 지연 | 1–8 ms | 1.3 ms |

"기준" 열도 `Text` 슬라이스 줄바꿈과 `-A16m`의 덕을 본다. 이 둘을 적용하기 전에는 같은 항목이 53 ms, 2,400 ms → 18 ms, 84–93 ms → 18 ms, 285 ms → 59–65 ms였다.

마지막 항목은 OCaml 원본에서 큰 차이(61 ms → 1.8 ms)가 났던 부분이다. GHC는 선점형 스레드와 여러 캐퍼빌리티를 쓰므로 같은 스레드에서 디코딩해도 다른 스레드가 멈추지 않아, 여기서는 별도 스레드로 옮기는 효과가 측정 잡음 수준이다. 남는 지연은 주로 GC 일시 정지다.

## 5. 프로토콜 코덱 (`packages/protocol`, 순수)

| 모듈 | 책임 |
| --- | --- |
| `JsonLine` | 한 줄(`ByteString`, 최대 16 MiB) → 객체인 `Value` 검증, 값 → 줄 인코딩 |
| `JsonAccess` | 예외 없는 필드 접근(`member`, `path`, `requiredString`)과 값 생성 도우미 |
| `QuestionCodec` | Claude(질문 문장이 ID)·Codex(`id` 필드) 질문 목록 디코딩 |
| `AuthorizationUrl` | Claude 로그인 출력에서 `https://(claude.com\|claude.ai\|platform.claude.com)/…oauth/authorize`만 추출(OSC 8 하이퍼링크 이스케이프 처리), Codex URL 검증. `Text`로 직접 파싱한다: `https://` 접두, `@` 없음, 포트 없음 또는 443, 호스트 완전 일치 |
| `ExecutablePath` | 실행 파일 후보 경로: `/`가 있으면 작업 디렉터리 기준 절대 경로 하나, 없으면 `PATH`의 절대 경로 항목만 |
| `HistoryLog` | 질문 이력 항목의 JSON 줄 인코딩(필드 순서 고정), 초 단위 시각 → UTC 문자열(`time`의 `iso8601Show`), 최근 항목 추리기(읽을 수 없는 줄은 건너뛰고 연달아 같은 질문은 하나로) |
| `SystemPromptFile` | `system-prompt.md` 바이트 → UTF-8 디코딩·앞뒤 공백 제거·`Prompt.validateSystemPrompt` |
| `RuntimeEnvironment` | 상속할 환경 변수 허용 목록(`PATH`·`HOME`·로캘·터미널·프록시·인증서 경로, `LC_`·`XDG_` 접두사, `HASKELL_AGENT_PASS_ENV`에 적은 이름)과 제공자별 제거 목록·추가 변수 계산. 허용 목록에 없는 변수(다른 서비스의 토큰 등)는 런타임에 넘기지 않는다. 추가 변수(Claude: `CLAUDE_CONFIG_DIR`·`DISABLE_AUTOUPDATER`·`DISABLE_UPDATES`, Codex: `CODEX_HOME`, Antigravity: 없음). 이름은 대소문자를 구분하지 않고 비교한다. 입력·출력은 `(이름, 값)` 쌍 목록 |
| `ClaudeProtocol` | `initialize` control_request, `user` 메시지, `control_response`(allow/deny/answers) 인코딩. `system/init`, `stream_event … text_delta`, `result`, `control_request can_use_tool` 디코딩. `auth status --json` 파싱 |
| `CodexProtocol` | JSON-RPC 요청/알림/응답 인코딩, 메시지 분류(`Response`, `Notification`, `ServerRequest`), 계정·로그인·모델·스레드·턴 결과 디코딩, 승인 요청 → `Interaction.Request`, 승인 응답 인코딩 |
| `ClaudeTurn` | Claude stream-json 턴의 순수 상태 머신. 초기화 응답 전 메시지 보류·재생(최대 1024), 권한 요청 대기, 종료 대기 |
| `CodexRpc` | JSON-RPC 요청 ID 발급과 알림 보류 큐(최대 1024)를 불변 값으로 관리 |
| `CodexTurn` | Codex 턴의 순수 상태 머신. 계정 확인 → 스레드 열기 → 턴 시작 → 알림 추적, 서버 요청은 결정 대기 |
| `AntigravityProtocol` | ACP 요청 인코딩(`"jsonrpc":"2.0"` 봉투), 초기화·세션·모델·업데이트·중단 사유 디코딩, 권한 요청과 응답 |
| `AntigravityTurn` | Antigravity 턴의 순수 상태 머신 |

`aeson`은 객체 키 순서를 보존하지 않는다(정렬해서 인코딩한다). 와이어 의미는 같고, 도구 승인 대화상자에 보이는 입력 JSON만 키 정렬 순서로 표시된다. 테스트는 문자열이 아니라 `Value`로 비교한다.

## 6. 역할과 컨텍스트 (`packages/application`, DCI)

```haskell
data Operator m = Operator
  { emit :: Event -> m ()
  , respond :: Interaction.Request -> m Interaction.Response
  }

data AccountKeeper m = AccountKeeper
  { provider :: Provider
  , login :: Bool -> (Event -> m ()) -> m (Either Error AuthStatus)
  , status :: m (Either Error AuthStatus)
  , logout :: m (Either Error ())
  , models :: m (Either Error [Model])
  }

data Agent m = Agent
  { provider :: Provider
  , prompt :: Prompt -> Operator m -> m (Either Error Completion)
  }

newtype Authorizer m = Authorizer {openUrl :: Text -> m (Either Text ())}

data Shell m = Shell
  { run :: Text -> (Text -> m ()) -> m (Either Error Int)
  , interact :: m (Either Error Int)
  }

data Navigator m = Navigator
  { resolve :: Text -> m (Either Error Text)
  , subdirectories :: Text -> m [Text]
  }

data Chronicle m = Chronicle
  { append :: Maybe Text -> Text -> m (Either Error ())
  , recent :: m (Either Error [Text])
  }
```

- 셸 · 작업 디렉터리 · 질문 이력도 역할과 컨텍스트를 거친다. `RunCommand`(`Shell`)는 빈 명령을 셸에 넘기지 않고, `ChangeDirectory`(`Navigator`)는 경로 확인과 완성 후보를, `KeepHistory`(`Chronicle`)는 `Keeping = Kept | Forgotten`에 따라 이력을 읽고 쓸지를 정한다. `Settings.history`가 이 `Keeping` 값이다. 조합 루트는 `Infrastructure.Shell.make` · `WorkDirectory.make` · `History.make`로 연기자를 만들어 컨텍스트에 넘길 뿐, 어댑터 함수를 직접 부르지 않는다.

- `Operator.respond`는 **블로킹**이다. 작업 스레드에서 호출되며, 그동안 런타임의 stdout 리더 스레드는 계속 줄을 큐에 넣는다.
- 어떤 연기자를 쓸지는 조합 루트(`packages/main/app/Main.hs`)만 안다.

## 7. 인프라 어댑터 (`packages/infrastructure`)

### 7.1 `Scope`, `Operation`
- `Scope.with`: 자원 수명 범위(Eio `Switch`에 해당). 범위가 끝나면 `onRelease`로 등록된 정리 동작을 **역순**으로 실행한다. 동기 예외는 무시하고 비동기 예외는 다시 던진다.
- `Scope.async` / `Scope.fork`: 범위에 묶인 스레드. 범위가 끝나면 취소된다.
- `Operation.run seconds f`: `System.Timeout.timeout` 안에서 `Scope.with f`를 실행한다. 시간 초과·오류·정상 종료 모두 범위 해제로 자식을 정리하고, 시간 초과는 `TimedOut`.

### 7.2 `Profile`
- `root` = 설정된 프로필 루트(`Application.Settings`가 읽은 `$HASKELL_AGENT_HOME`) 또는 `~/.haskell-agent`. 조합 루트가 시작할 때 한 번 정한다. `prepare root provider`가 `<root>/claude|codex|antigravity`를 만들고 권한을 0700으로 맞춘다. 루트와 제공자 디렉터리가 현재 사용자 소유인지, 제공자 디렉터리가 심볼릭 링크가 아닌 실제 디렉터리인지 확인하고, 잠금 파일은 `O_NOFOLLOW`로 연다. 실패하면 `ProfileUnavailable`.
- 디렉터리 생성은 **동시 호출에 안전**하다. 시작 시 세 제공자가 같은 루트를 동시에 준비하므로(4.6), 없는 것을 확인한 뒤 만드는 사이에 다른 스레드나 프로세스가 먼저 만들 수 있다. 그래서 "이미 존재" 오류는 그 경로가 디렉터리이면 성공으로 본다. 같은 이름의 일반 파일이 있으면 그대로 `ProfileUnavailable`이다.
- `withLock profile f`: `home/.operation.lock`에 `fcntl` 쓰기 잠금(`setLock`). 다른 프로세스가 쥐고 있으면 `ProfileBusy`.
- `withLockWaiting onWait profile f`: 채팅 턴용. 10 ms 간격으로 재시도하며 처음 기다릴 때 한 번만 `onWait`을 호출한다.
- 제약: `fcntl` 잠금은 프로세스 단위라 **같은 프로세스 안**의 두 작업은 서로 막지 못한다. TUI는 한 번에 한 작업만 실행하므로 다른 프로세스 간 직렬화만 보장한다. 시작 시의 상태 확인만 여러 스레드로 동시에 돌지만, 제공자마다 프로필과 잠금 파일이 달라 서로 겹치지 않는다.

### 7.2.1 `SystemPrompt`
- `path profile` = `home/system-prompt.md`. `attach profile prompt`가 매 턴 시작 시(프로필 잠금 안, 런타임을 띄우기 전) 파일을 읽어 `Prompt.options.systemPrompt`에 싣는다.
- 이 모듈은 파일을 읽기만 한다. 디코딩과 검증은 순수 `Protocol.SystemPromptFile.decode`, 턴의 지시문과 합치는 규칙은 도메인 `Prompt.withStandingInstructions`에 있다.
- 파일이 없거나 공백뿐이면 `Nothing`(런타임 기본값 유지). 내용은 앞뒤 공백을 자르고 `Prompt.validateSystemPrompt`(UTF-8, 64 KiB 이하, NUL 없음)를 통과해야 하며, 실패하면 `InvalidInput`.
- 64 KiB 상한은 Claude에 명령행 인자로 넘기므로 Linux의 인자당 한도(128 KiB)보다 충분히 작게 잡은 값이다.
- 프로토콜별 반영: Claude는 `--append-system-prompt=<text>`(값이 `-`로 시작해도 옵션으로 해석되지 않도록 `=` 형식), Codex는 `thread/start` · `thread/resume`의 `developerInstructions`, Antigravity는 ACP에 해당 필드가 없어 새 세션(`sessionId`가 없을 때)의 첫 `session/prompt` 앞에 `<system-instructions>` 블록으로 붙인다.

### 7.3 `Executable`, `Process`
- 후보 경로는 순수 `Protocol.ExecutablePath.candidates`가 계산한다: `/`가 있으면 현재 디렉터리 기준 절대 경로 하나, 없으면 정리된 환경의 `PATH` 중 **절대 경로 항목만** 후보로 쓴다. `Executable.resolve`는 그중 실행 가능한 일반 파일을 고르고, 없으면 `RuntimeNotFound`.
- `Process.spec profile executable cwd arguments`: `RuntimeEnvironment.prepare`로 환경을 정리한 뒤 실행 파일을 찾는다.
- `Process.spawn`: `createProcess`에 파이프 세 개, `create_group = True`, `close_fds = True`를 준다. 실행 파일은 절대 경로로 넘긴다.
- 자식은 **새 프로세스 그룹**의 리더가 되고 호출자의 `Scope`에 묶인다. 범위가 해제되면 그룹 전체에 `SIGKILL`을 보내고 리더를 회수한 뒤 핸들을 닫아(리더가 먼저 정상 종료하면 회수 직후에 한 번만 보내고 해제 때는 다시 보내지 않는다. 회수된 PID가 재사용된 뒤 엉뚱한 그룹에 신호가 가는 것을 막는다), 런타임이 띄운 손자 프로세스(도구 실행 등)까지 정리한다(통합 테스트로 확인).
- 런타임이 다른 프로세스 그룹에 있으므로 터미널의 Ctrl-C는 이 프로그램만 받는다.
- 종료 처리: 0 → 성공, 0이 아니면 `ProcessFailed code`, 시그널 종료는 `ProcessTerminated`.
- `SIGPIPE`는 무시한다. 런타임이 먼저 종료한 뒤 쓰면 `Process.write`가 오류를 돌려준다.

### 7.4 `LineChannel`, `JsonConnection`, `Rpc`
- `LineChannel.start`: stdout과 stderr를 각각 스레드로 읽어 `TBQueue`(용량 64)에 넣는다. 64 KiB 청크로 읽어 줄 단위로 자르고, 한 줄 상한(기본 16 MiB)을 넘으면 `Failed`. 끝의 `\r`은 제거한다. stderr는 항상 비워 자식이 막히지 않게 하고, `keepStderr`가 참인 줄만 전달한다(Claude 로그인 URL 탐지용).
- `JsonConnection`: JSON 줄 송수신. 빈 줄과 stderr는 건너뛰고, stdout이 닫히면 `ProtocolViolation "native runtime closed stdout"`. 이후의 수신은 계속 같은 오류를 돌려준다.
- `Rpc`: Codex JSON-RPC 클라이언트. 상태(마지막 ID, 보류 알림)는 순수 값 `Protocol.CodexRpc`이고 `Rpc`는 그것을 `IORef`로 감싼 얇은 어댑터다. `request`는 같은 ID 응답까지 수신하며 그 사이 알림은 보류하고 서버 요청은 `serve`가 만든 응답을 즉시 보낸다. `connectSealed`는 모든 송신에 봉투를 씌운다(ACP용).

### 7.5 `RuntimeContext`
- 조합 루트가 만드는 값: `Profile`, 실행 파일, 작업 디렉터리, 타임아웃, 클라이언트 버전, `Parallel`.
- `runExclusive context f`: `Operation.run` 안에서 `Profile.withLock`을 잡고 `f scope`를 실행한다. 모든 계정 작업이 이 경로를 쓴다.
- `runTurn context onWait f`: 대화 턴용. 잠금을 기다리며 처음 기다릴 때 `Status` 이벤트를 한 번 보낸다.

### 7.6 Claude 어댑터 (`ClaudeCli`, `ClaudeAccount`, `ClaudeChat`)

```
status : spawn [claude auth status --json] → stdout 전체(≤16 MiB) → ClaudeProtocol.parseAuthStatus
         종료 코드: 0, 또는 loggedIn=false 이면서 1 허용
login  : spawn [claude auth login] → stdout/stderr 줄마다 AuthorizationUrl.claudeLoginUrl
         → 새 URL이면 emit Authorization → 프로세스 성공 확인 → status → authenticated 확인
logout : spawn [claude auth logout]
models : [sonnet, opus, haiku]
prompt : status로 로그인 확인
         spawn [claude -p --output-format stream-json --verbose --include-partial-messages
                --input-format stream-json --permission-prompt-tool stdio
                --settings {"disableAllHooks":true} --strict-mcp-config --mcp-config <파일>
                --permission-mode <mode> [--model m] [--resume id]]
         → Protocol.ClaudeTurn 해석
```

MCP를 쓰지 않으므로 `{"mcpServers":{}}` 임시 파일(`mcp-*.json`)을 프로필 홈에 만들어 넘기고 턴 종료 시 삭제한다. `--allow-dangerously-skip-permissions`는 `bypassPermissions` 모드일 때만 넘긴다.

### 7.7 Codex 어댑터 (`CodexConnection`, `CodexAccount`, `CodexChat`)

```
connect : spawn [codex app-server --listen stdio://]
          → request initialize {clientInfo:{name:"haskell_agent",title:"Haskell Agent",version}}
          → notify initialized
status  : connect → account/read {refreshToken:true} → account null 여부
login   : connect → account/login/start {type:"chatgpt" | "chatgptDeviceCode"}
          → loginId, authUrl | verificationUrl(+userCode) → URL 검증 → emit Authorization
          → 알림 account/login/completed(loginId 일치) 대기 → success면 account/read
logout  : connect → account/logout
models  : connect → model/list {cursor,limit:100} 반복 (동일 커서·1만 개 초과 시 중단)
prompt  : connect → Protocol.CodexTurn 해석
          (account/read → thread/start|resume → turn/start → 알림 추적, 승인 요청은 Operator에게)
```

Codex 기본 정책은 `approvalPolicy = untrusted`, `sandbox = read-only`이며 TUI 명령 `/approval`·`/sandbox`로 바꾼다.

### 7.8 Antigravity 어댑터 (`AntigravityConnection`, `AntigravityAccount`, `AntigravityChat`)

공식 `agy` CLI의 `agy acp --gemini-dir <프로필 홈>`(Agent Client Protocol, stdio JSON-RPC 2.0)을 구동한다. Codex와 같은 `Rpc`·`CodexRpc`·`CodexProtocol.classify`를 재사용한다.

- **연결**: `initialize`(프로토콜 버전 1)를 보내고 `authMethods`에 `oauth-personal`이 있는지 확인한다.
- **상태**: `session/list`가 성공하면 로그인 상태, `-32000`이면 로그아웃 상태다. ACP는 계정 이메일을 주지 않으므로 `account = Nothing`이다.
- **로그인**: 이미 로그인돼 있으면 그대로 반환한다. 아니면 `authenticate`를 보내고 응답을 기다린다. 런타임이 브라우저를 직접 열기 때문에 URL은 TUI에 오지 않고 `Status` 이벤트로 안내한다. 완료 후 `session/list`로 검증한다.
- **자격 증명 위치**: 토큰은 `agy`가 OS 키링에 저장한다. `--gemini-dir`은 세션·설정만 격리하므로 같은 OS 사용자의 `agy` 로그인과 **공유**된다. 여기서 `/logout`하면 터미널의 `agy`도 로그아웃된다.
- **턴**: `session/new|resume` → 선택적 `session/set_mode` → 선택적 `session/set_model` → `session/prompt`. `session/request_permission`은 `allow_once`/`reject_once` 옵션을 고른다. `stopReason`이 `end_turn`이 아니면 `TurnFailed`다.
- **권한 모드(`/mode`)**: ACP 세션 응답의 `modes.availableModes`가 알리는 `default` · `accept-edits` · `auto` · `plan`을 `Chat.AntigravityMode`로 옮기고 `Prompt.Options.antigravityMode`에 둔다. 턴 상태 머신(`Protocol.AntigravityTurn`)은 세션을 연 뒤 `SelectingMode` 단계에서 `session/set_mode {sessionId, modeId}`를 보내고, 그다음 모델 선택과 프롬프트로 넘어간다. 새 세션이고 모드가 `default`일 때만 이 요청을 생략한다. 이어 가는 세션은 이전 턴에서 다른 모드였을 수 있으므로 `default`도 매번 보낸다. 런타임이 모드를 거절하면(`-32602 Unknown mode`) 프롬프트를 보내기 전에 턴이 실패한다. `agy acp` 1.5.23에서 요청과 `current_mode_update` 알림을 확인했다. 모드 목록은 런타임이 알리는 값을 코드에 고정해 둔 것이라 런타임이 목록을 바꾸면 따라 고쳐야 한다.

### 7.9 `SystemBrowser`
- `System.Info.os`가 `darwin`이면 `open`, 아니면 `xdg-open`을 실행한다. URL은 런타임 어댑터가 `AuthorizationUrl`로 검증한 것만 들어온다.

## 8. 터미널 UI (`packages/presentation`, `packages/main`)

명령줄 인터페이스는 작업 디렉터리 하나뿐이다. `haskell-agent [DIRECTORY]`는 인자를 하나까지 받으며(둘 이상이거나 `-`로 시작하거나 없는 디렉터리이면 종료 코드 2), 표준 입출력이 TTY가 아니면 종료 코드 1로 끝난다.

### 화면

```
 haskell-agent · Claude · signed in as me@example.com · model default · session 1a2b… · …/projects/demo   ; 헤더
 (대화 기록: 사용자 입력, 스트리밍 응답, 도구 진행, 안내, 오류)                        ; 스크롤 영역
 --------------------------------------------------------------------------------
 Tool request: Bash                                                                  ; 승인 대화상자(필요할 때)
 Allow this request once? [y] allow  [n] deny (Enter/Esc: deny)
  Waiting for Claude… (C-g to cancel)                                                ; 상태 줄
 › 입력 줄
```

대화 기록은 왼쪽 표식으로 세 가지를 구분한다. 색이 없어도, 복사한 글에서도 구분된다.

```
› src/A.hs의 테스트를 고쳐 줘          ; 요청: 빈 줄 + `› `(굵은 청록)
  └ Read completed · src/A.hs          ; 도구: `  └ `(회색). 이름, 상태, 대상
  └ Bash completed · cabal test
                                       ; 응답: 빈 줄 + `● `(자홍). 이어지는 줄은 두 칸 들여쓴다
● 실패 원인은 경계 조건이었습니다.
  고친 뒤 테스트가 통과합니다.
```

- 표식과 들여쓰기는 `Presentation.Transcript`가 붙인다. 응답은 스트리밍 중 마지막 줄만 다시 그리므로(4.6), `Tail`이 "이 줄이 응답의 첫 줄인가"(`opening`)를 들고 있어 다시 그려도 표식이 유지된다.
- 도구의 대상(`ToolActivity.subject`)은 `protocol`이 와이어에서 뽑는다. Claude는 도구 입력의 `command`·`file_path`·`pattern`·`url`·`query` 등에서 처음 있는 값을 쓴다. Codex와 Antigravity는 이름 자체가 명령이나 제목이라 따로 싣지 않는다. 한 줄로 접고 80자에서 자른다. 도구의 출력은 보이지 않는다.

### 명령과 키

명령은 `Command.sections` 한 곳에 묶음별로 정의한다. `/help` 출력과 `Usage:` 오류 안내가 모두 이 표에서 나오고, 선택지 목록은 도메인 타입에서 생성한다. 명령과 키 목록은 [README](../README.md#사용법)를 본다.

### 구조 (Elm 방식)
- `App`(순수): `start`, `update :: Model -> Message -> (Model, [Action])`. 메시지는 키 입력·붙여넣기·리사이즈·런타임 이벤트·작업 결과이고, 액션은 `CheckStatus`·`SignIn`·`SignOut`·`ListModels`·`SendTurn`·`Respond`·`Cancel`·`Quit`이다. 작업 중에는 런타임을 쓰는 명령을 막고 안내만 남긴다.
- 붙여넣기는 `Pasted Text` 메시지 하나로 온다. 줄바꿈·탭은 공백으로, 나머지 제어 문자는 버린다. 승인 대화상자가 열려 있으면 붙여넣기를 무시해, 붙여넣은 `y`가 도구 요청을 허용하지 못하게 한다.
- `View`(순수): `render :: Model -> (Image, (Int, Int))`. `Transcript`가 줄바꿈(공백 우선, 넓은 문자 폭 반영)과 제어 문자 제거를 맡는다.
- `Markdown`(순수): `highlight :: State -> Text -> (State, [Span])`. 논리 줄 하나를 스타일 구간으로 나누고, 상태(`Prose` / `Fenced 문자 길이`)를 다음 줄로 넘긴다. 구간 텍스트를 이어 붙이면 항상 입력 줄과 같다(기호를 지우지 않음, QuickCheck로 검증). 블록 규칙은 펜스(```` ``` ````/`~~~`, 여는 것 이상 길이로 닫음) → 제목 → 구분선 → 인용(중첩, 내부는 인용 색) → 목록 기호 → 인라인 순이다. 인라인은 코드 스팬(같은 길이의 백틱으로 닫음), `**`/`__`, `*`/`_`(내용 앞뒤 공백 불가, `_`는 단어 경계 필요), `[text](url)`/`![alt](src)`, `<http…>`, 맨 URL, 백슬래시 이스케이프를 인식하고 닫는 기호가 없으면 일반 텍스트로 둔다.
- `Org`(순수): `Markdown`과 같은 시그니처다. 상태는 `Prose` / `Verbatim 이름`(`src`·`example`·`export`·`comment` 블록, 내용은 코드 색) / `Quoted 이름`(`quote`·`verse` 블록, 내용은 인용 색에 인라인 강조)이고 `#+end_이름`(대소문자 무시)으로 닫는다. 블록 규칙은 `#+` 줄(블록 경계는 기호 색, 그 밖은 키워드 색) → 제목(첫 칸의 `*` 뒤 공백, `TODO`/`DONE`은 따로 색칠) → 주석(`# `) → 구분선(`-` 5개 이상) → 고정폭(`: `) → 서랍(`:NAME:`) → 목록 기호(체크박스 포함) → 인라인 순이다. 인라인 강조 `*` `/` `_` `+` `=` `~`는 Org 규칙대로 앞이 줄 처음·공백·`-('"{`이고 뒤가 줄 끝·공백·구두점일 때만 인정하며, `[[대상][설명]]`·`[[대상]]`·`<http…>`·맨 URL을 인식한다. 표·타임스탬프·태그는 강조하지 않는다.
- `Highlight`는 두 강조기가 공유하는 `Style`·`Span`과 URL 판별을, `Syntax`는 `ReplyFormat`에 따라 강조기를 고르는 합 타입 상태를 둔다. `Transcript.Assistant`는 형식을 함께 저장하므로 `/format` 전환 뒤에도 이전 답변은 받을 때의 규칙으로 다시 그려진다.
- 답변 형식은 `Prompt.Options.replyFormat`(`Chat.ReplyFormat`)에 있다. `Prompt.instructions`가 `system-prompt.md` 내용 뒤에 형식 지시문을 이어 붙이고, 세 프로토콜은 `systemPrompt` 대신 이 값을 런타임에 넘긴다. Claude와 Antigravity는 지시문을 대화 첫 요청에만 반영하므로 `/format`은 세션을 새로 시작한다.
- 4 KiB(`maxHighlightBytes`)를 넘는 줄은 상태를 바꾸지 않고 기본 스타일 한 가지로 그린다. 스트리밍 중 마지막 논리 줄은 매 델타마다 처음부터 다시 강조하므로(닫는 기호가 나중에 오면 앞부분 색이 바뀜) 비용이 줄 길이에 비례하는데, 이 상한 덕분에 긴 한 줄은 예전처럼 마지막 행만 다시 감싼다.
- `Transcript.Line`은 `[Segment {attr, text}]`이다. 줄바꿈은 바이트 범위(`wrapRanges`)를 계산해 구간을 범위별로 자르므로 색이 행 경계를 넘어 이어진다. 사용자·도구·알림·오류 항목은 구간 하나로 기존 색을 그대로 쓴다.
- `Model`은 응집된 하위 상태 둘을 따로 둔다. `Presentation.Composer`(`editor` · `history` · `recall` · `killed`)는 입력 줄이고, `edit` · `cut` · `sent` · `recalled` · `loaded` · `put`이 그 전이다. `Presentation.Inspection`(`checking` · `check` · `runner` · `alteration` · `changed` · `due` · `briefing` · `mending` · `repair` · `mend` · `proved`)은 검사 · 수리 상태이고, `noted`(도구가 파일을 바꿨음) · `answered`(턴이 끝남: 고친 흔적을 지우고 검사 빚을 정함) · `settled`(검사 빚 청산) · `rested` · `briefed` · `halted`가 그 전이다. 다른 모듈은 `inspected :: Model -> (Inspection -> Inspection) -> Model`과 `composed`로만 고친다. 참 · 거짓 플래그는 뜻이 드러나는 합 타입으로 바꿨다: `Alteration = Unaltered | Altered`(이전 `touched`), `Due = Settled | CheckDue`(이전 `owed`), `Pane.Visibility = Hidden | Shown`(이전 `Pane.shown`), `Pane.Opening = Manual | Automatic`(이전 `paneAuto`, 명령은 `SetPaneOpening`). 조합 루트의 `perform`도 계속 여부를 `Step = Continue | Stop`으로 돌려준다.
- 질문 이력: `App.start`와 제공자 전환이 `LoadHistory provider` 액션을 내고, 조합 루트가 `KeepHistory.recall`로 읽어 `HistoryLoaded provider [Text]`로 돌려주면 그 제공자를 쓰는 중일 때만 `Composer.history`를 바꾼다. 무엇을 이력에 남길지는 순수 함수 `App.remembered :: Action -> Maybe (Conversation, Text)`가 정한다(`SendTurn`은 입력 그대로, `VerifyClaim` · `TestProperty`는 `/prove …` · `/property …`). 조합 루트는 액션을 실행하기 전에 이 값을 `KeepHistory.record`에 넘긴다. 파일 쓰기는 `History.append`가 한다(`O_APPEND`·`O_NOFOLLOW`, 0600, 한 항목을 `write` 한 번으로 써서 여러 창이 같이 써도 줄이 섞이지 않는다). 읽기·쓰기 실패는 `HistoryFailed`로 화면에 알리고 턴은 그대로 진행한다. 항목 인코딩과 최근 항목 추리기는 순수 `Protocol.HistoryLog`에 있고 `History`는 파일을 열고 읽고 쓰기만 한다. UTC 시각 문자열은 `epochTime` 값을 `HistoryLog.timestamp`가 `time`의 `iso8601Show`로 만든다.
- `Editor`(순수): 커서가 있는 한 줄 편집기. `Approval`은 요청 설명과 질문 답 해석, `Render`는 상태·모델·오류 문구, `ToolNames`는 ID로 도구 이름을 기억한다.
- `main/app/Terminal.hs`: `vty` 초기화와 종료, 붙여넣기 모드 켜기, 프레임 그리기, 이벤트를 `App.Message`로 변환.
- `main/app/Main.hs`(조합 루트): `TQueue`에 메시지를 모아 한 번에 처리한 뒤 다시 그린다. 액션마다 최상위 `Scope`에 묶인 작업 스레드를 띄우고 취소 `MVar`와 `race`로 경쟁시킨다. 승인 요청(`Operator.respond`)은 `MVar`를 만들어 `Asked` 메시지를 보낸 뒤 사용자의 `Respond`를 기다린다. SIGTERM·SIGHUP을 받으면 UI 루프를 끝내고, 범위 해제가 남은 작업과 자식 프로세스를 정리한다.

### 설정

명령줄 인자와 환경 변수의 해석은 순수 함수 `Application.Settings.parse :: [String] -> (String -> Maybe String) -> Maybe Settings` 하나가 맡는다(기본값, 범위 검사, 인자와 변수의 우선순위, 잘못된 인자 거절). 조합 루트는 시작할 때 `getArgs`와 `getEnvironment`를 한 번 읽어 넘기고 결과 값을 세션에 담아 쓴다. 변수 이름과 판단은 `main`에 없다. 자식 프로세스 환경을 거르는 `HASKELL_AGENT_PASS_ENV`만 `Protocol.RuntimeEnvironment`(순수)에 따로 있다.

- 프로필 루트: `$HASKELL_AGENT_HOME` 또는 `~/.haskell-agent`.
- 런타임 실행 파일: 기본은 `PATH`의 `claude`/`codex`/`agy`. `HASKELL_AGENT_CLAUDE_EXECUTABLE`·`HASKELL_AGENT_CODEX_EXECUTABLE`·`HASKELL_AGENT_ANTIGRAVITY_EXECUTABLE`로 바꿀 수 있다.
- 작업 디렉터리: 명령줄 인자, `HASKELL_AGENT_WORKDIR`, 실행한 현재 디렉터리 순으로 정하고 실행 중에는 `/cd`로 바꾼다. 작업 제한 시간은 300초.
  - 작업 디렉터리는 **순수 모델 `App.Model.directory` 한 곳에만** 있다. 조합 루트는 따로 들지 않고, 액션을 실행할 때마다 `update`가 돌려준 모델의 값을 `perform`에 넘겨 `RuntimeContext`·`ProjectCheck.Settings`·질문 이력을 만든다. 프로세스의 현재 디렉터리는 바꾸지 않으므로 상대 경로로 준 `HASKELL_AGENT_HOME`과 실행 파일은 계속 실행한 디렉터리 기준이다.
  - `/cd`는 다른 작업과 같은 경로(`runOperation`)를 탄다. `App.update`는 `ChangeDirectory` 액션만 내고, 조합 루트는 경로를 풀어 확인한 결과를 `DirectoryChanged`로 돌려줄 뿐이다. 받아들일지는 `update`가 정한다. 경로 계산은 순수 `Protocol.WorkPath.locate`, 정규화와 존재 확인은 `Infrastructure.WorkDirectory.resolve`가 한다. 작업 중에는 거절되므로 진행 중인 턴의 디렉터리가 바뀌지 않는다.
  - 디렉터리가 바뀌면 `App.update`가 새 세션을 시작하고 이전 디렉터리에 대한 상태(변경 추적, 밀린 검사, 실패 보고, 수리 루프)를 비운다. 런타임의 세션이 디렉터리에 묶여 있어 이어 갈 수 없기 때문이다.
  - 헤더 끝에 작업 디렉터리를 보인다(화면 폭의 1/3, 최소 12칸까지. 넘으면 끝부분만 남긴다).
  - Tab 완성: 입력이 `/cd `로 시작하면 `Input.key`가 `CompleteDirectory` 액션을 낸다. 조합 루트는 작업 스레드에서 `WorkDirectory.subdirectories`로 후보 이름을 읽어 `DirectoryCompleted`로 돌려준다(걸러 내기와 정렬은 순수 `Protocol.WorkPath.matching`). 무엇을 입력창에 채울지는 순수 `Presentation.PathCompletion.apply`가 정한다. 답이 오기 전에 입력이 바뀌었으면 버린다. 작업 상태(`Phase`)를 바꾸지 않으므로 턴이 진행 중일 때도 쓸 수 있다.
  - 작업 디렉터리는 울타리가 아니다. 쓰기 범위는 런타임의 권한 정책이 정한다.
- 스크롤: 대화 기록(`Model.scroll`)과 Pane(`Pane.offset`)은 따로 스크롤한다. 휠 메시지는 `Wheel 줄수 (열, 행)`으로 포인터 위치를 싣고, `Input.wheel`이 순수 함수 `Pane.covers`로 그 위치가 Pane 안인지 판정해 대상을 고른다. `View`와 같은 배치 함수(`Pane.beside` · `Pane.beneath`)를 써서 그린 것과 판정이 어긋나지 않게 한다. 넘치는 대화상자가 있으면 전처럼 대화상자가 휠을 받는다. 포커스를 옮기지 않고 다른 영역을 스크롤하는 키로 수정 키가 붙은 PgUp/PgDn과 Alt-↑/↓를 받는다. vty가 `ESC[5;2~` 꼴(수정 키가 붙은 PgUp/PgDn)을 해석하지 못해 입력 줄에 글자로 들어가므로 `Terminal`이 `configInputMap`으로 이 여섯 가지를 등록한다. Home/End는 입력 줄이 비어 있을 때만 맨 처음/맨 끝 이동으로 쓰고, 그 밖에는 줄 편집이다.
- Emacs 키와 포커스: `Model.focus`(`OnInput` · `OnConversation` · `OnPane`)가 어느 영역이 키를 받는지, `Model.chord`(`NoChord` · `ControlX` · `MetaNext`)가 누르다 만 접두 키를 나타낸다. `Input.key`는 먼저 `chord`를 본다. `ControlX`면 `afterControlX`가 `o`(다음 영역) · `1`/`0`(Pane 닫기) · `C-c`(종료)를 처리하고 그 밖의 키는 접두만 버린다. `MetaNext`면 다음 키에 `MMeta`를 붙여 `dispatch`에 넘기므로 `ESC v`와 `M-v`가 같은 경로를 탄다. 대화상자가 있을 때는 Esc가 종전대로 거절 · 취소다. 실제 포커스는 `Model.area`로 읽는다. 대화상자가 있거나 Pane이 닫혔는데 `OnPane`이면 `OnInput`으로 본다. 그래서 Pane이 닫히는 모든 경로에서 `focus`를 따로 고치지 않아도 된다. 스크롤 키(`C-v` · `M-v` · `M-<` · `M->` · PgUp/PgDn)는 포커스 영역을 대상으로 하되 입력 줄에서는 대화 기록을 대상으로 한다. `C-n` · `C-p`는 입력 줄에서는 이력, 읽는 중에는 한 줄 스크롤이다. 읽는 중에 글자 키나 Enter를 누르면 입력 줄로 돌아간다(글자는 입력되고 Enter는 보내지 않는다). 지운 텍스트는 `Model.killed` 하나에 남아 `C-y`로 붙인다(kill ring은 없다). `C-u` · `C-w`는 Emacs의 universal-argument · kill-region이 아니라 readline 방식이고, `C-c`는 기존 단계별 취소를 유지한다. `C-s` 검색은 넣지 않았다.
- 프로젝트 검사와 속성 테스트의 격리: 에이전트가 파일 편집만 승인받아도 `Makefile`이나 테스트 코드를 고쳐 자동 검사로 임의 명령을 돌릴 수 있으므로, `Infrastructure.ProjectCheck`는 명령을 `bwrap` 안에서 실행한다. 인자는 순수 `Protocol.Bubblewrap.workspace`가 만든다: 모든 이름 공간 분리(네트워크 없음), 루트 읽기 전용, `/tmp` · `/run`은 빈 tmpfs(`/run`의 소켓을 숨긴다), 홈은 `--overlay-src` · `--tmp-overlay`로 덮어 쓰기는 되지만 버려지게 하고, 작업 디렉터리만 `--bind`로 실제 쓰기를 허용한다. 홈을 읽기 전용으로만 두면 `cabal test`가 로그를 못 써서 테스트가 통과해도 0이 아닌 상태로 끝났다. 실행 전에 같은 인자로 `bwrap --version`을 돌려 격리가 시작되는지 확인하고, `bwrap`이 없거나 시작하지 못하면 검사 실패가 아니라 오류로 거부한다(검사 실패로 보이면 수리 루프가 헛돈다). 환경 변수는 `RuntimeEnvironment.reduced`(런타임과 같은 허용 목록)만 넘긴다. 이 목록에서 `SSH_AUTH_SOCK`을 뺐으므로 런타임도 기본으로는 SSH 에이전트를 쓰지 못한다. `Settings.sandbox`(`Sandboxed | Unsandboxed`, `HASKELL_AGENT_SANDBOX=off`)가 Lean과 검사 모두에 적용되고, 꺼져 있으면 조합 루트가 실행할 때마다 알린다.
- 명령 실행 Pane(`!명령`, `/pane`)과 셸(`/shell`):
  - Pane의 상태는 순수 `Presentation.Pane`(`Pane {runs :: [Run], offset, shown}`, `Run {origin, command, rows, status}`, `Origin = User | Agent 도구ID`, `Status = Running | Exited Int | Stopped Text | Done | Failed`)이고 `Model.pane :: Maybe Pane`에 든다. 화면을 어떻게 나눌지도 순수 함수 `Pane.split :: (Int, Int) -> Maybe Pane -> Split`(`Whole` · `Side 폭` · `Below 높이`)이 정하며, `View`와 줄바꿈 폭 계산(`Model.transcriptWidth`)이 같은 함수를 쓴다. Pane이 열리거나 숨겨지면 `reflow`로 대화 기록을 새 폭에 다시 맞춘다.
  - `!명령`은 다른 작업과 같은 경로를 탄다. `Console.run`이 Pane을 열고 `RunShell` 액션을 내면, 조합 루트가 `runOperation` 안에서 `RunCommand.run`(연기자는 `Infrastructure.Shell`)을 돌려 줄마다 `ShellOutput`, 끝나면 `ShellFinished (Either Error Int)`를 보낸다. 그래서 취소(Ctrl-C), 제한 시간(1800초), 프로세스 그룹 정리, "작업 중에는 다른 명령 거절"이 그대로 적용된다. `Shell.run`은 `Process` · `LineChannel`을 재사용하고 표준 입력을 닫는다.
  - 출력 줄은 색 조각(`[Segment]`)으로 보관한다(실행마다 최근 2000줄). `Presentation.Ansi.line :: Paint -> Text -> (Paint, [Segment])`이 SGR만 해석하고 그 밖의 제어 문자열(CSI · OSC)과 `\r` 앞부분은 지운다. 색 상태 `Paint`는 `Run.paint`에 두어 줄을 넘어 이어진다. 프로그램이 색을 전혀 쓰지 않은 줄에만 `Presentation.ShellSyntax.output`의 규칙(심각도 낱말, `파일:줄:열:` 위치, diff)을 적용한다. diff의 `+` · `-`는 `@@ ` 줄을 본 뒤에만(`Run.mark = Changes`) 색을 입혀 목록 기호 같은 줄을 잘못 칠하지 않는다. 머리줄은 `ShellSyntax.command`가 낱말 단위로 나눈다(따옴표, 연산자, 연산자 뒤의 프로그램 이름). 에이전트에게 넘기는 실패 보고문은 색을 뺀 글자만 쓴다. `Infrastructure.Shell.run`은 `NO_COLOR`가 없을 때 `FORCE_COLOR` · `CLICOLOR_FORCE`를 자식 환경에 넣는다. pty를 붙이지 않으므로 이 변수를 따르지 않는 프로그램은 색을 내지 않는다. 터미널 에뮬레이터를 만들지 않고 줄 로그로 다루는 것이 의도된 범위다.
  - 에이전트가 실행한 셸 명령도 같은 Pane에 기록한다. `Kernel.ToolActivity`에 `command`(셸 명령 전문), `output`(`Piece 조각 | Whole 전체`), `exit`(종료 상태)를 두고 세 코덱이 채운다. Claude는 `Bash` 도구의 `input.command`와 `tool_result`의 `content`(문자열 또는 `text` 블록 목록)에서, Codex는 `commandExecution` 항목의 `command` · `aggregatedOutput` · `exitCode`와 `item/commandExecution/outputDelta` 알림의 `delta`(→ `Piece`)에서, Antigravity는 `kind`가 `execute`인 도구 호출의 `rawInput.CommandLine`과 `rawOutput.output` · `rawOutput.exit_code`에서 읽는다(`output` 앞의 `Created At…Command output:` 머리말은 떼어 낸다). Codex의 형식은 `codex app-server generate-json-schema`(0.173.0)로, Antigravity의 형식은 `agy acp`(1.5.23)의 실제 턴으로 확인했다. `App.showTool`이 `ToolNames`로 id별 명령을 기억해 둔 뒤 `Console.agentRan`에 넘기면, 처음 본 id는 `Pane.begin (Agent id)`로 실행을 만들고 실행 중의 `Piece`는 `Pane.feed`가 줄로 이어 붙이고(줄이 끝나지 않은 부분은 `Run.partial`에 둔다), 완료·실패는 `Pane.record`가 **id로** 그 실행을 찾아 상태를 채운다. `Whole`이 오면 그때까지 받은 조각을 그것으로 바꾸고, 오지 않으면 받은 조각을 그대로 둔다. 그래서 나란히 실행된 명령의 결과가 뒤섞이지 않는다. 종료 상태를 아는 제공자는 `Exited N`으로, 모르는 Claude는 `Done` · `Failed`로 끝난다. Antigravity는 명령이 실패해도 도구 상태를 `completed`로 알리므로 종료 상태가 있어야 실패가 보인다. `Model.paneAuto`(기본 켜짐)이면 에이전트의 새 실행이 Pane을 열고(`Pane.reveal`), 화면 분할이 달라졌을 때만 대화 기록을 다시 맞춘다. `/pane off`로 끄면 열지 않고 처음 한 번만 안내를 남긴다.
  - 0이 아닌 종료 상태면 `Pane.report`가 만든 보고문을 `Model.briefing`에 넣는다. `/check`의 실패 보고와 같은 통로이므로 다음 턴에 함께 전송된다. 에이전트가 실행한 명령은 에이전트가 이미 결과를 알고 있으므로 보고하지 않는다.
  - `/shell`은 작업이 아니다. `OpenShell` 액션을 받은 조합 루트가 UI 스레드에서 `Terminal.suspend`로 vty와 입력 스레드를 내리고 `Shell.interactive`(`$SHELL`, 터미널 상속, `delegate_ctlc`)를 기다린 뒤 vty를 다시 만들고 `ShellClosed`와 `Resized`를 보낸다. 그동안 다른 스레드가 보낸 메시지는 큐에 쌓였다가 돌아온 뒤 처리된다. `Terminal`은 이를 위해 vty와 입력 스레드를 `IORef`로 쥔다.
- 워커 수: `HASKELL_AGENT_DOMAINS`.

## 9. 오류·보안·신뢰성 규칙

- 토큰·프롬프트·응답을 로그나 오류 메시지에 넣지 않는다. 오류는 `Error`의 고정 문구 + 제공자가 준 짧은 사유만.
- 브라우저로 여는 URL은 허용 호스트·https·사용자정보 없음·443 포트를 모두 만족해야 한다.
- 모든 외부 줄 입력은 16 MiB 상한, 대기 큐 1024 상한, 모델 1만 개 상한.
- 모든 작업은 제한 시간(300초) 안에서 실행되며 초과 시 범위 해제로 자식을 정리하고 `TimedOut`.
- 프로필 디렉터리는 0700, 동시 작업은 프로필 잠금으로 직렬화. 프로필 디렉터리 생성은 경쟁 상태에서도 실패하지 않는다(7.2).

## 10. 테스트 전략

| 계층 | 방식 | 예 |
| --- | --- | --- |
| kernel·identity·chat | `tasty-hunit` 단위 테스트, 상태 머신은 신호 열을 접어 결과 비교 | `Conversation.record`가 세션 ID를 갱신, `Prompt.validate` 경계값(멀티바이트 포함), `SignIn`이 같은 링크를 한 번만 알림 |
| protocol | 녹화 JSONL 픽스처 → 디코딩 결과 비교, 인코딩 결과 `Value` 비교, **프로세스 없이** 턴 상태 머신 구동 | Claude 초기화 전 메시지 보류, Codex 승인 요청 → `Decided` → `accept` 응답, 악성 호스트 URL 거부 |
| application | 가짜 역할 레코드(`IORef`로 호출 기록) | 로그인 후 미인증이면 `LoginFailed`, 브라우저 실패 시에도 URL 표시 |
| infrastructure | **가짜 실행 파일**: 시나리오를 재생하는 `fake-runtime`을 실행 파일 경로로 주입. 환경 변수와 프로필을 공유하므로 이 스위트만 순차 실행 | 승인 요청 → deny 응답 왕복, 타임아웃 시 자식과 손자 프로세스 종료, 잘못된 JSON → `ProtocolViolation`, 새 루트에서 모든 제공자 프로필을 동시에 준비해도 실패 없음 |
| presentation | `Command`·`Editor`·`Transcript`·`App.update`·`View.render` 순수 테스트, 줄바꿈 캐시는 QuickCheck | 명령 파싱, 스트리밍 텍스트 합치기, 승인 대화상자 응답, Ctrl-C 단계별 동작, 화면 크기 맞춤 |
| architecture | `cabal.project`·패키지별 `.cabal`·소스 스캔 | 워크스페이스 구성, 패키지 이름, 의존성 방향, 바운디드 컨텍스트 독립성, 순수 계층의 효과·가변 상태 금지, export 목록, 주석 금지, 공개 실행 파일은 하나 |

`main`에는 자동 테스트가 없다. 가짜 런타임을 붙여 가상 터미널에서 구동하는 방식으로 시작·턴·승인·취소·종료 시 프로세스 정리를 확인했고, 실제 계정을 쓰는 확인은 `make run`으로 TUI를 열어 `/login`과 메시지 전송을 해 보는 체크리스트로 둔다.

## 11. OCaml 원본과 달라진 점

| 항목 | OCaml (`ocaml-agent`) | Haskell (`haskell-agent`) |
| --- | --- | --- |
| 빌드 | dune 워크스페이스, 라이브러리 7개 | cabal 워크스페이스, 패키지 12개(라이브러리 8개 = 원본의 7개 + `reasoning`, 테스트 도우미 `testkit`, 조합 루트, 아키텍처 테스트, 벤치) |
| 동시성 | Eio 파이버·`Switch`·`Promise`·`Stream` | GHC 스레드·`Scope`·`MVar`·`TBQueue`/`TQueue` |
| 취소 | `Eio.Cancel.Cancelled` | 비동기 예외(`async`의 취소, `System.Timeout`) |
| CPU 병렬 | `Eio.Executor_pool`(도메인 풀) | 스파크(`parListChunk`)와 스레드 + `force` |
| 역할 | 1급 모듈 시그니처 | 모나드에 다형인 함수 레코드 |
| 순수성 강제 | 의존 패키지와 소스 스캔 | 타입(`IO` 없음) + 같은 스캔 |
| 공개 표면 | `.mli` | export 목록(`-Wmissing-export-lists`) |
| JSON | `yojson`(키 순서 보존) | `aeson`(키 순서 비보존) |
| URL 검증 | `uri` + `re` | `Text` 직접 파싱 |
| 터미널 | `notty-community` + 직접 구현한 raw 모드·입력 루프·크기 폴링 | `vty`가 전부 처리, 크기 변경은 이벤트 |
| 붙여넣기 | 시작/끝 신호와 낱개 키, `pasting` 상태 | `Pasted Text` 메시지 하나, 승인 대화상자 중에는 무시 |
| 프로필 잠금 | `lockf` | `fcntl` 잠금 |
| 브라우저 명령 선택 | `uname -s` 실행 | `System.Info.os` |
| 이름 | `OCAML_AGENT_*`, `~/.ocaml-agent` | `HASKELL_AGENT_*`, `~/.haskell-agent` |
| Windows | `run.ps1`·`release.ps1` 제공 | 지원하지 않음 |

## 12. 구현 순서 (증분)

| 단계 | 내용 | 완료 기준 |
| --- | --- | --- |
| H0 | cabal 워크스페이스, 디렉터리 뼈대, `Makefile`, 포맷·린트 설정 | 빈 테스트 통과 |
| H1 | `kernel`·`identity`·`chat`과 테스트 | 상태 머신 단위 테스트 통과 |
| H2 | `protocol`과 픽스처 테스트 | 프로토콜 테스트 통과 |
| H3 | `application`과 가짜 역할 테스트 | 통과 |
| H4 | `presentation`과 테스트 | 순수 테스트와 QuickCheck 통과 |
| H5 | `infrastructure` 기반과 가짜 런타임 | 왕복·타임아웃·손자 프로세스 정리 테스트 통과 |
| H6 | 제공자 어댑터와 `SystemBrowser` | 가짜 런타임 통합 테스트 통과 |
| H7 | `main` 조합 루트와 터미널 루프 | 가상 터미널에서 턴·승인·취소·종료 확인 |
| H8 | 아키텍처 테스트, 벤치, 문서, 스크립트 | 규칙 검사와 벤치 수치 기록 |

## 13. 열린 질문

1. **실제 CLI 검증**: `claude`·`codex`·`agy` 실제 런타임과 실제 계정으로는 아직 확인하지 않았다. 가짜 런타임과 녹화 픽스처로만 검증했다.
2. **Linux 패키지 의존성**: `release.sh`의 `.deb` 의존성(`libc6, libgmp10, libtinfo6`)은 Linux에서 빌드해 확인하지 않았다.
3. **Codex 일시 오류**: 원본에서 로그인 직후 첫 턴의 `thread/start`가 `-32603 workspace routing discovery timed out`으로 실패한 적이 있다. 재현되면 이 오류만 한 번 재시도할지 검토한다.
4. **턴 해석 루프 중복**: `CodexChat`과 `AntigravityChat`의 해석 루프가 거의 같다. 머신 타입이 달라 그대로 뒀다.

## 14. 확장 설계(초안): Lean 검증 루프

N1~N6을 구현했다: 도메인 `reasoning`, 순수 코덱 `LeanProtocol`, `Verifier` 역할과 `VerifyClaim` 컨텍스트, `lean`을 실행하는 어댑터 `LeanCheck`, TUI 명령 `/prove`·`/proof`, 그리고 Lake 프로젝트의 빌드된 라이브러리(Mathlib 등)를 가져와 쓰는 설정(N6, 14.11). 상주 프로세스와 두 번째 백엔드는 측정 결과에 따라 **보류했다**(14.11). 1~13절의 채팅 에이전트(신경망 쪽) 위에 기호 검증기를 얹어 신경-기호 에이전트로 만든다. 첫 기호 백엔드는 Lean 4다.

검증된 범위: 가짜 에이전트 런타임과 실제 Lean 4.36.0(코어, 그리고 Mathlib v4.36.0)으로 전체 흐름을 가상 터미널에서 확인했다. 실제 `claude` 계정(Claude Code 2.1.335)으로 `/prove`를 세 번 돌려 확인했다(2026-12-04): 코어 Lean에서 참인 주장 → 첫 시도에 `Verified`, Mathlib에서 실수 부등식 → 첫 시도에 `Verified`(`nlinarith`), 거짓 주장("모든 자연수는 짝수") → 3회 시도 후 `Unverified`. 거짓 주장에서 모델은 첫 시도부터 반례를 들어 증명할 수 없다고 답했지만 "반증됨" 결과가 없어 시도 횟수를 모두 썼다. 이를 계기로 반증 경로를 넣었고(14.12), 같은 주장을 다시 돌려 첫 시도에 `Refuted`가 나오는 것을 확인했다. 실제 `agy` 계정(Antigravity)으로도 두 번 돌렸다(2026-12-04): 참인 주장 → 첫 시도에 `Verified`, 거짓 주장 → `Refuted`. 단, Antigravity는 증명을 쓰는 턴에서 스스로 `lean`을 실행하려고 명령 승인을 요청했다. 승인 요청에 답하지 않으면 턴이 300초 뒤 시간 초과로 끝나고, 거절하면 그 시도는 블록 없는 답으로 소진된 뒤 다음 시도에서 반증이 통과했다(14.10의 11번, 이후 고침). 실제 `codex` 계정(codex-cli 0.173.0)으로도 세 번 돌렸다(2026-12-04, 도구 요청 자동 거절을 넣은 뒤): 코어 Lean에서 참인 주장 → 첫 시도에 `Verified`(`omega`), 거짓 주장 → 첫 시도에 `Refuted`, Mathlib에서 실수 부등식 → 첫 시도에 `Verified`(`nlinarith`). 도구 요청은 없었다. 그 뒤 Antigravity도 Mathlib에서 같은 실수 부등식을 돌려 도구 요청 없이 첫 시도에 `Verified`가 나왔다. 세 런타임 모두 명제 승인은 시험 스크립트가 눌렀고, 사람이 화면을 보며 쓴 것은 아니다.

### 14.1 목표와 범위

사용자가 자연어로 쓴 주장을 에이전트가 Lean 명제와 증명으로 옮기고, 하네스가 Lean으로 검사한 결과를 **검증됨 / 미검증**으로 구분해 보여 준다.

| 포함 (1단계) | 제외 (이후 단계) |
| --- | --- |
| 명령 `/prove <주장>`, 그리고 일반 대화 답변에 든 주장의 자동 검사(14.13) | 답변 속 주장을 하네스가 스스로 찾아내는 일 |
| 기본은 코어 Lean(`import` 없음): `decide`·`omega`·`simp`·`grind` 등. 설정하면 Lake 프로젝트의 빌드된 모듈을 가져온다(N6) | 프로젝트를 빌드·갱신하는 일(`lake build`, 캐시 내려받기) |
| 검사마다 `lean` 프로세스 하나 | 상주 프로세스(Lean REPL, LSP) |
| 명제 하나 + 증명 하나, 필요하면 명제가 말하는 Lean 정의(14.15) | 보조 정리, 여러 명제 |
| 실패 시 오류를 되먹여 재시도 | 증명 탐색(전술 단위 상호작용), 반례 생성 |
| Lean 백엔드 하나 | SMT 솔버·규칙 엔진 등 다른 백엔드 |

"범용"은 모든 질문을 검증한다는 뜻이 아니다. **기호 백엔드를 역할 뒤에 두어 교체할 수 있는 하네스**라는 뜻이고, 형식화할 수 없는 주장은 미검증으로 남는다.

### 14.2 핵심 결정

| # | 결정 | 근거 |
| --- | --- | --- |
| D11 | 검증은 **하네스가 강제하는 루프**다. 에이전트가 고르는 도구가 아니다. | 런타임 CLI는 스스로 `lean`을 실행할 수 있지만 그러면 검증 여부를 모델이 정한다. 하네스가 돌려야 건너뛸 수 없고 결과를 타입으로 구분할 수 있다. |
| D12 | **명제는 하네스가 소유**한다. 에이전트는 명제 문장과 증명 본문을 따로 내고, 검사할 소스는 하네스가 조립한다. | 에이전트가 정리 문장을 쉬운 것으로 바꿔 통과시키는 것을 막는다. |
| D13 | 형식화한 명제는 **사용자 승인**을 받은 뒤 증명 단계로 넘어간다. | Lean은 증명이 명제에 맞는지만 확인한다. 명제가 주장과 같은 뜻인지는 사람만 판단할 수 있다. |
| D14 | 판정은 종료 코드가 아니라 **`#print axioms` 결과**로 한다. | `sorry`는 경고라서 종료 코드가 0이다(14.6). 공리 목록에 `sorryAx`나 허용하지 않은 공리가 있으면 미검증이다. |
| D15 | Lean도 **자식 프로세스**로 구동한다: `lean --json --stdin`. 소스는 표준 입력으로 넘기고 파일을 만들지 않는다. | D1과 같은 방식이라 `Process`·`Scope`·`LineChannel`·타임아웃을 그대로 쓴다. 출력은 메시지 하나가 JSON 한 줄이다. |
| D16 | 에이전트가 낸 텍스트는 **검사 전에 순수 정책으로 거른다**(금지 토큰, 길이 상한). | Lean 소스는 정교화 중에 임의 코드를 실행할 수 있다(`#eval`, `run_cmd` 등). |
| D18 | 라이브러리는 **하네스가 `import` 줄을 붙여** 쓴다. 에이전트 텍스트의 `import` 금지는 그대로다. 가져올 모듈 이름은 값 객체 `Library`로 검증한다. | 무엇을 가져올지는 사용자 설정이지 모델의 선택이 아니다. 모듈 이름이 줄을 벗어나 명령을 끼워 넣지 못하게 한다. |
| D19 | 프로젝트에서는 **빌드된 `.olean` 디렉터리만** 읽는다. `lake`를 실행하지 않고, 격리 안에는 그 디렉터리들만 읽기 전용으로 보인다. | `lake`는 `lakefile`의 코드를 실행하고 네트워크를 쓸 수 있다. 디렉터리 규칙(`.lake/packages/*/.lake/build/lib/lean`)만 따르면 실행 없이 `LEAN_PATH`를 만들 수 있다. |
| D17 | 기호 백엔드는 역할 `Verifier m` 뒤에 둔다. 어댑터는 **보고만** 하고 판정은 순수 도메인이 한다. | 4.3의 "해석기는 결정을 내리지 않는다"와 같다. 백엔드를 바꿔도 판정 규칙과 루프는 그대로다. |

### 14.3 구조

새 바운디드 컨텍스트 `reasoning`을 추가한다. `identity`·`chat`과 서로 모른다.

```
packages/
├── kernel/src/Kernel/           + VerificationActivity (검증 활동), Event·Error에 생성자 추가   [N1 구현]
├── reasoning/                   ; 바운디드 컨텍스트 "검증". 의존성: kernel                      [N1 구현]
│   └── src/Reasoning/           Claim Statement Proof Diagnostic Report Verdict Inquiry Library
│                                Draft(답변에서 Lean 블록 추출) Request(에이전트 요청문)
│                                Policy(금지 토큰·허용 공리·상한·판정) Verification(상태 머신)
├── protocol/src/Protocol/       + LeanProtocol (순수: 소스 조립, --json 메시지 디코딩,   [N2 구현]
│                                  공리 목록 파싱, 진단 위치 환산)
├── application/src/Application/ + Roles/Verifier, Contexts/VerifyClaim                        [N3 구현]
├── protocol/src/Protocol/       + Bubblewrap (순수: 격리 실행 인자)                             [N4 구현]
├── infrastructure/src/Infrastructure/
│                                + LeanCheck (Verifier 연기자)                                   [N4 구현]
├── infrastructure/lean/         ; 실제 Lean으로 도는 테스트 스위트 `lean-test`                  [N4 구현]
├── presentation/src/Presentation/                                                             [N5 구현]
│                                Command(/prove, /proof), Transcript(Verified 항목),
│                                Approval(명제 승인 문구), App(VerifyClaim 액션)
└── main/app/Main.hs             LeanCheck를 한 번 준비해 보관, VerifyClaim 실행              [N5 구현]
```

- `tests/architecture`의 `domain`에 `reasoning`을 넣었다. 허용 의존성은 `kernel`·`text`뿐이고, 순수 계층 검사와 "바운디드 컨텍스트는 서로 모른다" 검사를 받는다. 바깥 계층(`protocol`·`application`·`infrastructure`·`presentation`)은 `reasoning`에 의존할 수 있다.
- 조합 루트가 `LeanCheck`를 `Verifier IO`로 주입한다. 실행 파일은 `PATH`의 `lean`이고 `HASKELL_AGENT_LEAN_EXECUTABLE`로 바꾼다. `LeanCheck.prepare`는 첫 `/prove` 때 한 번 실행하고 결과를 `MVar`에 보관한다. 준비에 실패하면 보관하지 않아 다음 `/prove`가 다시 시도한다.

### 14.4 도메인 모델 (`packages/reasoning`, 순수)

```haskell
newtype Claim = Claim Text                 -- 사용자의 자연어 주장. validate: 비어 있지 않음, 상한 이하
newtype Statement = Statement Text         -- Lean 명제 식. 생성자 비공개, Statement.admit으로만 만든다
newtype Proof = Proof Text                 -- 전술 블록 본문. 생성자 비공개, Proof.admit으로만 만든다
data Inquiry = WellFormed Statement | Holds Statement Proof   -- 검증기에 묻는 것

data Severity = Information | Warning | Failure
data Diagnostic = Diagnostic {severity :: Severity, line :: Int, column :: Int, message :: Text}
data Report = Report {diagnostics :: [Diagnostic], axioms :: Maybe [Text]}

data Verdict
  = Verified {axioms :: [Text]}
  | Rejected Reason
data Reason
  = Errors [Diagnostic]                    -- 오류 진단이 있다
  | Incomplete                             -- sorryAx에 의존한다
  | ForeignAxioms [Text]                   -- 허용 목록 밖의 공리에 의존한다
  | Unconfirmed                            -- 공리 목록을 받지 못했다
```

`Policy`가 판정 규칙을 한곳에 둔다.

| 규칙 | 값 |
| --- | --- |
| 허용 공리 | `propext`, `Classical.choice`, `Quot.sound` |
| 금지 단어(명제·증명 공통) | `sorry`, `admit`, `native_decide`, `axiom`, `import`, 코드 실행(`run_cmd`, `run_tac`, `run_elab`, `run_meta`, `by_elab`, `unsafe`, `partial`, `extern`, `implemented_by`, `initialize`, `builtin_initialize`), 문법 확장(`macro`, `macro_rules`, `syntax`, `declare_syntax_cat`, `elab`, `elab_rules`, `notation`, `infix`·`infixl`·`infixr`·`prefix`·`postfix`), 선언·범위(`theorem`, `lemma`, `def`, `abbrev`, `instance`, `structure`, `inductive`, `class`, `opaque`, `example`, `mutual`, `deriving`, `namespace`, `section`, `end`, `export`, `variable`, `universe`, `noncomputable`, `set_option`, `attribute`). 전체 목록은 `Policy.forbiddenWords` |
| 금지 기호(공통) | 블록 주석 여는 기호 `/-`, `#` 바로 뒤에 글자가 오는 명령(`#eval`, `#print` 등. `#[1, 2]`는 허용) |
| 금지 기호(명제만) | `:=`, `--` |
| 제어 문자 | `\r`은 지우고, 줄바꿈·탭 밖의 제어 문자가 있으면 거부 |
| 길이 상한 | 주장 4 KiB, 명제 4 KiB, 증명 64 KiB (UTF-8 바이트) |
| 시도 횟수 | 증명 3회, 명제 형식화 2회 |
| 되먹임 상한 | 진단 앞에서부터 8개, 합계 4 KiB |

- `judge :: Report -> Verdict`: 오류 진단이 있으면 `Errors`, 공리 목록이 없으면 `Unconfirmed`, `sorryAx`가 있으면 `Incomplete`, 허용 목록 밖이 있으면 `ForeignAxioms`, 아니면 `Verified`.
- 금지 단어는 식별자 문자(글자·숫자·`_`·`'`·`.`)로 끊은 토큰을 다시 `.`으로 나눈 **조각 전체**와 비교한다. `sorry.elim`은 걸리고 `sorry_free`·`Nat.partial_sum`은 걸리지 않는다.
- 선언·범위 단어를 막는 이유: 증명 본문이 `namespace X`를 열고 `theorem claim`을 다시 선언하면 뒤따르는 `#print axioms claim`이 `X.claim`을 가리킬 수 있다.
- 금지 토큰 검사는 **1차 방어선일 뿐**이다. 문자열 검사는 완전하지 않으므로 프로세스 격리(14.6)와 함께 쓴다.

### 14.5 상태 머신 `Reasoning.Verification`

4.4와 같은 모양(`step`·`need`)이다.

```
Formalizing{attempt}
  ─ Drafted text ─▶ Screening{statement}        ; 명제가 정교화되는지 Lean으로 확인
Screening
  ─ Checked ok ───▶ Confirming{statement}       ; 사용자에게 명제 승인 요청
  ─ Checked 오류 ─▶ Formalizing{attempt+1} | Unverified
Confirming
  ─ Approved ─────▶ Proving{statement, attempt}
  ─ Declined ─────▶ Abandoned
Proving
  ─ Drafted text ─▶ Checking{statement, proof, attempt}
Checking
  ─ Checked Verified ─▶ Proved{statement, proof, axioms}
  ─ Checked Rejected ─▶ Proving{attempt+1} | Unverified{statement, reason}
어느 상태에서든 Broke error ─▶ Failed error
```

| 구분 | 값 |
| --- | --- |
| 입력(`Signal`) | `Drafted Text`(에이전트 답변 전문) · `Checked Report` · `Approved` · `Declined` · `Broke Error` |
| 출력 | `step :: Verification -> Signal -> (Verification, [Event])`. 단계에 들어갈 때마다 `Event.Verification`을 낸다 |
| 요구(`need`) | `Draft Text`(에이전트에게 보낼 요청문) · `Check Inquiry` · `Confirm {claim, statement}` · `Done Outcome` |
| 결과(`Outcome`) | `Proved {statement, proof, axioms}` · `Unverified {subject, reason}` · `Abandoned Statement` · `Failed Error` |

- 끝난 상태는 `Concluded Outcome` 하나이고 이후 입력은 모두 무시한다. 상태에 맞지 않는 입력(예: `Confirming`에서 `Drafted`)도 무시한다.
- 에이전트 답변에서 Lean 코드를 뽑는 규칙은 `Reasoning.Draft`에 있다: `lean` 또는 `lean4`로 표시한 펜스 블록 중 **마지막** 것을 쓴다. 표시 없는 블록과 닫히지 않은 블록은 쓰지 않는다. 요청문을 쓰는 쪽과 답을 읽는 쪽이 같은 컨텍스트에 있도록 `protocol`이 아니라 도메인에 뒀다.
- 에이전트 답변에서 Lean 코드를 뽑지 못하거나 `Policy`가 거부하면, Lean을 실행하지 않고 그 사유를 되먹여 시도 횟수를 하나 쓴다.
- 재시도 요청문에는 명제, 직전 증명, 잘라 낸 진단만 넣는다. 요청문 작성은 순수 함수 `Request.formalize`·`Request.prove`다.
- `Failed`는 이벤트를 내지 않는다. 오류는 컨텍스트의 `Left`로 돌아간다.
- "승인받지 않은 명제를 증명하는 상태"는 표현할 수 없다. `Proving`은 `Confirming`에서 `Approved`로만 들어간다.

### 14.6 Lean 프로토콜과 어댑터

`Protocol.LeanProtocol`(순수)이 소스를 조립한다. 명제 확인용과 증명 검사용 두 가지다.

```lean
#check ((
<명제>
) : Prop)
```

```lean
theorem claim :
  <명제, 두 칸 들여쓰기>
  := by
  <증명 본문, 두 칸 들여쓰기>
#print axioms _root_.claim
```

에이전트가 쓴 텍스트는 항상 **자기 줄에서 시작**한다. 그래서 진단의 줄·열을 본문 기준으로 되돌리는 계산이 뺄셈 하나다. 빈 줄은 들여쓰지 않는다.

```haskell
data Source = Source {text, bodyLine, bodyLength, indentation, axiomsLine :: Maybe Int}
assemble :: Inquiry -> Source
decode   :: Value -> Either Error Diagnostic       -- --json 한 줄
axioms   :: Text -> Maybe [Text]                   -- 공리 안내문 파싱
report   :: Source -> [Diagnostic] -> Report       -- 공리 줄 분리 + 위치 환산
```

- 공리 조회는 `_root_.claim`으로 한다. 증명 본문이 이름 공간을 열어도 하네스의 정리를 가리킨다(금지 단어와 겹치는 2차 방어).
- `report`가 진단 위치를 **본문 기준**(1부터 시작하는 줄, 들여쓰기를 뺀 열)으로 바꾼다. 본문 밖에서 난 진단(예: `:= by` 줄에 붙는 `unsolved goals`)은 1행 0열로 옮긴다.
- **판정에 쓰는 줄은 하네스가 안다.** `#print axioms _root_.claim`이 놓인 줄 번호를 조립할 때 기록하고, 그 줄에서 나온 `information` 메시지가 **정확히 하나**일 때만 공리 목록으로 읽는다. 다른 줄의 같은 모양 메시지는 일반 진단으로 남고, 그 줄에 둘 이상이면 공리 목록은 `Nothing`이다. 그 줄의 `error`(예: 정리가 선언되지 않음)는 진단으로 남는다.
- 메시지 형식: `'claim' depends on axioms: [a, b]` 또는 `'claim' does not depend on any axioms`. 목록이 여러 줄로 접혀도 읽는다. 다른 이름(`'X.claim'`)이거나 형식이 조금이라도 다르면 `axioms = Nothing`이다.
- `--json` 출력은 한 줄에 객체 하나이고 `severity`(`information`·`warning`·`error`), `data`, `pos.line`, `pos.column`을 읽는다. 디코딩은 기존 `JsonLine`·`JsonAccess`를 쓴다. 모르는 심각도나 빠진 필드는 `VerifierFailed`다(조용히 넘기면 오류를 놓칠 수 있다).

Lean 4.36.0에서 확인한 동작(2026-12-04):

| 입력 | 종료 코드 | 공리 줄 |
| --- | --- | --- |
| 올바른 증명 | 0 | `[propext, Quot.sound]` 등 |
| 전술 실패 | 1 | `[sorryAx]` + `error` 메시지 |
| `sorry` 사용 | **0** | `[sorryAx]` + `warning` |
| `#check`에 없는 식별자 | 1 | `error` 메시지 |
| 증명 본문이 `namespace X`에서 `claim`을 다시 선언 | 0 | `[sorryAx]` (`_root_.claim`이 원래 정리를 가리킴) |

위 경우를 포함한 실제 출력 10건을 `packages/protocol/test/fixtures/lean-*.jsonl`에 녹화했다.

코어 Lean만 쓰면 검사 한 번이 0.3~1.6초다.

`Infrastructure.LeanCheck`:

```haskell
data Settings = Settings {executable, sandbox :: Maybe String, root, timeout, memoryMegabytes}
data Isolation = Confined | Unconfined Text
prepare   :: Settings -> IO (Either Error LeanCheck)     -- 한 번: 실행 파일 찾기, 격리 시험
isolation :: LeanCheck -> Isolation
verifier  :: LeanCheck -> Verifier IO
elaborate :: LeanCheck -> Text -> IO (Either Error [Diagnostic])   -- 원시 소스 실행(테스트용)
```

```
prepare : 환경을 줄인다(LeanProtocol.environment: PATH·HOME·ELAN_HOME·LANG·LC_*)
          → PATH에서 lean을 찾는다(없으면 VerifierNotFound)
          → <root>/lean 작업 디렉터리(0700)
          → spawn [lean --print-prefix] → <prefix>/bin/lean 이 있으면 그 파일을 직접 쓴다
          → 격리 시험: spawn [bwrap … -- <lean> --version] 이 0으로 끝나면 Confined
check   : spawn [(bwrap … --) <lean> --json --stdin --threads=1 --memory=<MiB>]
          → stdout·stderr 리더를 먼저 띄우고 stdin에 소스를 쓴 뒤 닫는다
          → stdout 줄마다 JsonLine.decode → LeanProtocol.decode → 종료 대기
          → 종료 코드 0·1이면 LeanProtocol.report, 그 밖이면 VerifierFailed
```

- **`elan` 프록시를 거치지 않는다.** `PATH`의 `lean`은 보통 `elan` 프록시이고, 네트워크가 막힌 격리 안에서는 채널 조회를 기다리느라 검사 한 번에 5초가 걸렸다. `--print-prefix`로 툴체인 위치를 한 번 알아낸 뒤 실제 실행 파일을 직접 띄우면 0.2~0.5초다. 조회가 실패하면 찾은 파일을 그대로 쓴다.
- **격리**(`Protocol.Bubblewrap`): `--unshare-all --die-with-parent --new-session`, 루트 전체를 읽기 전용으로 붙이고, `/tmp`·`/var/tmp`·`/run`·`/mnt`·`/media`·`$HOME` 중 있는 것을 빈 tmpfs로 덮은 뒤, Lean 툴체인 디렉터리만 읽기 전용으로 되살린다. 작업 디렉터리는 격리 안의 `/tmp`다. 이 PC(bubblewrap 0.12.0)에서 확인한 결과: 홈 디렉터리 내용이 보이지 않고, 네트워크 이름 조회가 실패하고, 쓰기는 tmpfs에만 되고, 다른 프로세스가 보이지 않는다.
- 격리를 쓸 수 없으면(`bwrap` 없음, 사용자 이름 공간 금지 등) **실행을 거부**한다(`VerifierFailed`, 처음에는 격리 없이 실행하고 알리기만 했다). 격리 없이 실행하는 것은 `HASKELL_AGENT_SANDBOX=off`(`Settings.sandbox = Unsandboxed`)일 때뿐이고, 이때 `Unconfined 사유`를 돌려주며 조합 루트가 `Status` 이벤트로 한 번 알린다(N5). 홈 밖(`/srv` 등)에 있는 파일은 격리 안에서도 읽을 수 있다.
- 검사 한 번의 제한 시간은 30초, 메모리 상한은 2048 MiB다. **시간 초과는 오류가 아니라 거부**다: `LeanProtocol.unfinished`가 "Lean did not finish within N seconds" 진단을 담은 `Report`를 만들고, 상태 머신은 이것을 되먹여 시도 횟수를 하나 쓴다. 느린 전술 하나 때문에 검증 전체가 실패로 끝나지 않게 한 것이다.
- 종료 코드 0·1 밖(충돌, 시그널), JSON이 아닌 출력 줄, 16 MiB를 넘는 출력은 `VerifierFailed`이고 검증 전체가 `Failed`로 끝난다. stderr는 읽어서 버린다.
- 범위 해제가 프로세스 그룹을 정리한다(7.3). `bwrap`은 `--new-session`으로 다른 세션에 자식을 두지만 `--die-with-parent`와 PID 이름 공간 때문에 `bwrap`이 죽으면 함께 끝난다.
- `Kernel.Error`의 `VerifierNotFound Text`, `VerifierFailed Text`를 쓴다(N1에서 추가). `Process`가 내는 `RuntimeNotFound`·`RuntimeStartFailed`·`ProtocolViolation`은 검증기 오류로 바꿔 돌려준다.
- 실행 파일 이름을 바꾸는 `HASKELL_AGENT_LEAN_EXECUTABLE`은 조합 루트가 읽어 `Settings.executable`에 넣는다.

### 14.7 역할과 컨텍스트

```haskell
VerifyClaim.run
  :: (Monad m)
  => Agent m -> Verifier m -> Operator m
  -> Conversation -> Claim
  -> m (Conversation, Outcome)
```

- 결과에 `Either`가 없다. 실패는 `Outcome`의 `Failed Error` 하나로만 표현하고, 실패해도 그때까지 진행한 `Conversation`(세션 ID, 턴 기록)을 돌려준다.

- 해석 루프는 `need`에 따라 세 역할 중 하나를 부른다: `Draft` → `TakeTurn.run`(Agent), `Check` → `Verifier.check`, `Confirm` → `Operator.respond`. 역할이 돌려준 `Left`는 `Broke` 입력이 된다. 판단 로직은 없다.
- 상태 머신이 낸 `Event.Verification`은 `Operator.emit`으로 보낸다. 에이전트 턴의 이벤트(스트리밍 텍스트 등)와 같은 통로로 순서대로 나간다.
- 에이전트 턴은 기존 `TakeTurn`을 그대로 쓰므로 세션이 이어지고, 스트리밍·도구 승인·취소도 그대로 동작한다.
- 명제 승인은 `Interaction.Request`의 `StatementApproval {claim :: Text, statement :: Text}`로 기존 승인 대화상자에서 받는다. `Allow`만 승인이고 `Deny`·`Cancelled`·`Answers`는 모두 거절(`Abandoned`)이다. `chat`이 `reasoning`을 모르도록 필드는 `Text`다. N3에서는 `Approval.describe`가 주장과 명제를 보여 주는 것까지만 했고, 대화상자 문구는 N5에서 다듬는다.
- 검증 중 에이전트의 **도구 사용은 막지 않는다.** 판정은 하네스의 검사만으로 정해지므로, 에이전트가 직접 `lean`을 돌려 보는 것은 시도 횟수를 아끼는 보조 수단이다.

### 14.8 화면

```
 › /prove addition of natural numbers is commutative
 ```lean                                                              ; 에이전트 답변(스트리밍)
 ∀ a b : Nat, a + b = b + a
 ```
 --------------------------------------------------------------------
 Statement to prove                                                   ; 승인 대화상자
   claim: addition of natural numbers is commutative
   statement:
     ∀ a b : Nat, a + b = b + a
 Does this statement say what you meant? [y] yes  [n] no (Enter/Esc: no)
 Confirmed the statement
 Rejected; trying again: Writing a proof (attempt 2/3)                ; 재시도할 때만
 ✔ Verified · ∀ a b : Nat, a + b = b + a · axioms: propext, Quot.sound
  Checking the proof (attempt 2/3)… (C-g to cancel)                   ; 상태 줄
```

| 명령 | 동작 |
| --- | --- |
| `/prove CLAIM` | `Claim.validate`를 통과하면 `VerifyClaim` 액션을 낸다. 다른 작업 중이면 거절한다. 입력 이력에 `/prove …`로 남는다 |
| `/proof` | 마지막으로 검증된 명제와 증명을 Lean 코드 블록으로 다시 보여 준다. 작업 중에도 쓸 수 있다 |

- `Kernel.Event`의 `Verification VerificationActivity`로 진행을 알린다. `VerificationActivity`는 `ToolActivity`처럼 kernel에 두는 표시용 값이다: `Progress {stage, attempt, limit}`(단계는 `Formalizing`·`Screening`·`Confirming`·`Proving`·`Checking`) · `Verified` · `Unverified` · `Abandoned`.
- `Progress`는 **상태 줄 문구만 바꾸고** 대화 기록에 남기지 않는다. 형식화나 증명을 다시 시도할 때(`attempt > 1`)만 안내 한 줄을 남긴다.
- `Verified`는 전용 항목 `Transcript.Verified`(밝은 녹색, 굵게), `Unverified`는 `Failure`(명제와 마지막 진단), `Abandoned`는 안내문이다.
- 에이전트 답변 본문과 검증 결과는 **다른 항목**이다. 에이전트가 답변에 "증명됨"이라고 써도 검증 표시는 하네스의 판정에서만 나온다.
- 명제 승인은 기존 승인 대화상자를 쓴다. 문구(`Approval.prompt`)와 결과 안내(`Approval.verdict`: "Confirmed/Declined the statement")만 다르고, 0.5초 무장 지연·끝까지 읽어야 승인·붙여넣기 무시 규칙은 그대로다.
- `App`의 메시지 `VerificationFinished (Either Error (Conversation, Outcome))`가 대화를 갱신하고, `Proved`이면 명제와 증명을 `Model.proved`에 보관한다. `Left`는 취소나 준비 실패다.
- 격리 없이 실행하게 되면(`Unconfined`) 조합 루트가 `Status` 이벤트 "Lean runs without a sandbox: 사유."를 한 번 보낸다.
- 한계: 거부된 증명에 대한 Lean 진단은 에이전트에게만 되먹이고 화면에는 보이지 않는다. 마지막 시도가 실패했을 때만 `Unverified`에 진단이 나온다.

### 14.9 테스트와 구현 순서

| 계층 | 방식 |
| --- | --- |
| reasoning | 신호 열을 접어 상태 비교. `judge` 진리표, 금지 토큰 경계값, 시도 횟수 소진, 승인 없이 `Proving`에 못 들어감 |
| protocol | 녹화한 `lean --json` 출력 픽스처 10건 → `Report`와 `Policy.judge`·`Policy.screen` 결과 비교. 소스 조립 결과 문자열과 줄 번호, 다른 줄의 가짜 공리 메시지 무시 |
| application | 가짜 `Agent`·`Verifier`·`Operator`. 거절 시 `Abandoned`, 재시도 요청문에 진단 포함 |
| infrastructure | `fake-runtime`이 `--json --stdin`으로 불리면 가짜 Lean이 된다(소스에 든 표식 단어로 시나리오 선택). 종료 코드 0·1 허용, 그 밖의 코드와 JSON 아닌 출력은 `VerifierFailed`, 시간 초과는 거부 보고, 환경 변수 축소, `lean`·`bwrap` 없음 |
| 실제 Lean | 스위트 `lean-test`(12건, `HASKELL_AGENT_LEAN_PROJECT`를 주면 Mathlib 5건 추가). `lean`이 없으면 `skipped`를 찍고 성공으로 끝난다. `assemble`이 만든 소스를 실제로 검사(여러 줄 명제, 구조화된 증명 포함), 이름 공간 우회, 시간 초과, 격리(같은 탐침이 격리 없이는 파일을 읽고 격리 안에서는 못 읽음), 대본 에이전트 + 실제 Lean으로 `VerifyClaim` 전체 흐름 |

| 단계 | 내용 | 완료 기준 |
| --- | --- | --- |
| N1 ✔ | `reasoning` 라이브러리, kernel 확장, 아키텍처 규칙 | 상태 머신·정책 테스트 통과 (`reasoning-test` 56건) |
| N2 ✔ | `LeanProtocol`과 픽스처 | 프로토콜 테스트 통과 (`protocol-test`의 `lean` 19건) |
| N3 ✔ | `Verifier` 역할, `VerifyClaim`, `StatementApproval` | 가짜 역할 테스트 통과 (`application-test`의 `verification` 9건) |
| N4 ✔ | `LeanCheck`, 격리 | 가짜 런타임(`infrastructure-test`의 `lean check` 10건)과 실제 Lean 스위트(`lean-test` 12건) 통과 |
| N5 ✔ | `/prove`·`/proof`, 승인 대화상자, 검증 항목, 조합 루트 | 순수 UI 테스트 통과(`presentation-test`에 9건 추가). 가상 터미널에서 가짜 Claude 런타임(`FAKE_SCENARIO=prove`) + 실제 Lean으로 형식화 → 승인 → 거부(`rfl`) → 재시도(`omega`) → `Verified` → `/proof` 확인, 종료 후 남은 프로세스 없음 |
| N6 ✔ | Lake 프로젝트의 라이브러리(Mathlib) 가져오기. 상주 프로세스·두 번째 백엔드는 보류 | 14.11. `reasoning-test` 62건, `protocol-test` 102건, `application-test` 21건, `infrastructure-test`의 `lean check` 16건, `lean-test` 17건(Mathlib 프로젝트 지정 시). 가상 터미널에서 Mathlib 모드로 로딩 알림 → 승인 → 재시도 → `Verified` 확인 |

### 14.10 열린 질문

1. **선행 조건**: 13절 1번(실제 CLI 미검증)이 먼저 풀려야 한다. 에이전트 턴이 실제로 돌지 않으면 이 루프도 돌지 않는다.
2. **금지 토큰의 한계**: 문자열 검사는 우회될 수 있고 정상 증명을 거부할 수도 있다(예: 식별자 안의 `partial`). 토큰 경계 규칙을 어디까지 정교하게 할지, 조립한 소스를 독립 검사기(`lean4checker` 계열)로 한 번 더 확인할지 정해야 한다.
3. **격리 없는 환경**: `bwrap`이 없는 Linux와 macOS에서는 거부한다(`HASKELL_AGENT_SANDBOX=off`로만 실행). macOS의 `sandbox-exec`를 붙일지는 정해야 한다.
4. **명제 승인의 부담**: 사용자가 Lean 문법을 읽지 못하면 승인이 형식적이 된다. 명제를 자연어로 되풀어 함께 보여 줄 수 있지만 그 되풀이도 검증되지 않은 모델 출력이다.
5. **Mathlib**: N6에서 도입했다(14.11). 남은 것은 검사마다 드는 약 3초와 메모리 한도다.
6. **Lean 버전 의존**: 공리 메시지 문구와 `--json` 필드는 4.36.0 기준이다. 버전이 바뀌면 깨질 수 있으므로 시작 시 `lean --version`을 확인하고 실제 Lean 스위트로 감시한다. 문구가 달라지면 파서는 `Nothing`을 돌려주므로 잘못 통과시키지는 않고 전부 미검증이 된다.
8. **픽스처와 조립기의 연결**: 픽스처는 `assemble`과 같은 모양의 소스를 손으로 써서 녹화했다. 조립기를 바꾸면 픽스처를 다시 녹화해야 한다. `lean-test`가 조립기 출력을 실제 Lean에 넣어 보므로 어긋나면 거기서 드러난다.
9. **검사 중 취소**: `runOperation`이 취소 신호와 경쟁시키므로 Ctrl-C는 작업 스레드에 비동기 예외로 전달되고 범위 해제가 `lean`을 정리하게 되어 있다. 정상 종료 후 남은 프로세스가 없는 것은 확인했지만, **검사 도중 Ctrl-C를 누르는 경우는 따로 시험하지 않았다.**
10. **전체 제한 시간 없음**: 에이전트 턴(300초)과 검사(30초)마다 제한이 있을 뿐 `/prove` 전체에는 없다. 최악의 경우 턴 5회와 검사 5회를 모두 기다린다.
11. **검증 턴의 도구 사용**: 런타임이 도구를 가진 채로 형식화·증명 턴을 돌기 때문에 에이전트가 직접 `lean`을 실행해 보려 한다(Antigravity에서 관찰). 판정은 여전히 하네스의 검사만으로 정해지므로 건전성 문제는 아니지만, 승인 대화상자가 끼어들고 거절하면 시도 한 번이 소진된다. **해결**: 두 요청문에 "도구를 쓰거나 명령을 실행하지 말라. Lean은 답한 뒤 하네스가 실행한다"를 넣었고, `VerifyClaim`은 검증 턴 동안 에이전트의 모든 요청(도구·명령·파일 변경·질문)을 사용자에게 묻지 않고 거절하며 `Status` 이벤트로 알린다. 사용자에게 가는 요청은 명제 승인뿐이다. 고친 뒤 Antigravity로 같은 거짓 주장을 다시 돌려 도구 요청 없이 첫 시도에 `Refuted`가 나왔다. 실제 런타임에서 자동 거절이 일어나는 경우는 관찰하지 못했고 가짜 역할 테스트로만 확인했다. 런타임 쪽에서 도구를 아예 끄지는 않았다.
7. **Antigravity 세션**: 형식화·증명 요청이 같은 대화에 섞인다. 검증용 턴을 별도 세션으로 뗄지 정해야 한다.

### 14.11 N6: 라이브러리 가져오기 (Mathlib)

**측정** (이 PC: 12코어, 61 GiB, Lean 4.36.0, Mathlib v4.36.0, `--threads=1`)

| 항목 | 값 |
| --- | --- |
| 코어 Lean 검사 | 0.2~0.5초 |
| `import Mathlib` 첫 실행(페이지 캐시 없음) | 약 24초 |
| `import Mathlib` 이후 실행 | 약 3초 |
| `import Mathlib.Tactic`만 | 약 1.7초 |
| `import Mathlib`에 필요한 `--memory` | 6144로는 실패(`memory_exception`, 신호 6), 8192로 성공. 메모리에 사상한 `.olean`이 한도에 포함된다 |
| 격리(`bwrap`) 안에서 | 같은 시간으로 동작 |

**결정**

- **검사마다 프로세스 하나를 유지한다.** 증명 한 건에 검사는 최대 5회이고 에이전트 턴이 수십 초라서 검사당 3초는 전체 시간을 지배하지 않는다. 상주 프로세스(REPL·LSP)는 약 2.5초를 줄이는 대신 6 GiB 넘는 프로세스를 계속 띄워 두고, 검사 사이에 상태가 새지 않음을 따로 보장해야 하며, 지금의 "검사마다 새 격리" 성질을 잃는다. **보류한다.** 다시 볼 조건: 전술 단위 상호작용(증명 탐색)을 넣거나 한 주장에 검사가 수십 회로 늘 때.
- **두 번째 백엔드는 보류한다.** 이 PC에 SMT 솔버가 없고(`z3`, `cvc5` 없음), Mathlib의 `omega`·`linarith`·`nlinarith`·`polyrith`·`decide`가 같은 판정 경로(공리 목록) 안에서 그 역할의 상당 부분을 한다. 역할 `Verifier m`은 이미 백엔드 중립이라 추가할 때 도메인은 바뀌지 않는다.

**구조**

| 위치 | 내용 |
| --- | --- |
| `Reasoning.Library` | 가져올 모듈 이름. `admit`은 ASCII 점 구분 식별자만 받는다. `parse`는 쉼표·공백으로 나눈 목록(최대 16개, 중복 제거) |
| `Reasoning.Request` | 요청문이 가져온 모듈을 알려 준다("already imported: Mathlib"). 목록이 비면 기존 문구("core Lean 4 only") |
| `Reasoning.Verification.need` | `[Library]`를 받아 요청문에 넘긴다. 상태에는 넣지 않는다 |
| `Verifier m` | 필드 `libraries :: [Library]` 추가. `VerifyClaim`이 `need`에 넘긴다 |
| `LeanProtocol` | `assemble`이 `import` 줄을 맨 앞에 붙이고 `bodyLine`·`axiomsLine`을 그만큼 민다. `preamble`, `libraryDirectories`, `searchPath`(`LEAN_PATH`) |
| `LeanCheck` | `Settings`에 `project`·`imports`. `withProject`는 제한을 120초·16384 MiB로 올린다 |

`LeanCheck.prepare`의 프로젝트 처리:

1. 프로젝트 경로를 정규화하고 `.lake/packages/*/.lake/build/lib/lean`과 `.lake/build/lib/lean` 가운데 **존재하는 디렉터리**만 모은다. 하나도 없으면 `VerifierFailed`.
2. `lean --print-prefix`를 **프로젝트 디렉터리에서** 실행한다. `elan`이 그 프로젝트의 `lean-toolchain`을 따르므로 `.olean`과 맞는 툴체인이 잡힌다.
3. 모은 디렉터리를 `LEAN_PATH`로 넘기고 격리 안에서 읽기 전용으로 보이게 한다. 프로젝트의 나머지(소스, `lakefile`, `lean-toolchain`)는 보이지 않는다.
4. `import` 줄만 든 소스를 한 번 검사한다. 모듈이 없거나 툴체인이 맞지 않으면 여기서 Lean의 첫 오류 줄로 실패하고, 성공하면 페이지 캐시가 채워져 이후 검사가 빨라진다. 조합 루트는 그 전에 `Loading Mathlib…` 상태를 알린다.

설정: `HASKELL_AGENT_LEAN_PROJECT`(Lake 프로젝트 디렉터리, 없으면 코어 Lean), `HASKELL_AGENT_LEAN_IMPORTS`(기본 `Mathlib`).

**확인한 것과 못 한 것**

- 실제 Mathlib으로 확인: 실수 명제의 형식 검사, `positivity` 증명 검증, 실패 위치가 증명 줄로 환산됨, `decide +native`는 Lean 오류 없이 통과하지만 공리 목록에 `claim._native.decide.ax_1_1`이 들어가 허용 목록 검사에서 거부됨, 격리 안에서 프로젝트의 `lean-toolchain`을 읽지 못함.
- **하지 않은 것**: 프로젝트 빌드(사용자가 `lake build`나 `lake exe cache get`을 미리 해야 한다). 프로젝트의 `leanOptions`(`relaxedAutoImplicit` 등) 적용. `LEAN_PATH` 없이 모듈 위치를 넘기는 새 Lake 캐시 배치 지원. Mathlib 전술이 금지 토큰에 걸리는 경우의 조사(예: `set_option … in`, `notation` 계열은 계속 거부된다). 메모리 한도 16384 MiB가 무거운 증명에 충분한지.
- 네트워크를 쓰는 전술(`polyrith`, `exact?`의 원격 검색 등)은 격리 안에서 실패한다. 의도한 동작이다.

### 14.12 반증 (`Refuted`)

거짓 주장에 대해 "증명 실패"와 "거짓임이 확인됨"을 구분한다. 에이전트가 거짓이라고 **말하는 것**은 검증이 아니므로, 부정 명제의 증명을 Lean이 받아들였을 때만 `Refuted`다.

| 위치 | 내용 |
| --- | --- |
| `Reasoning.Draft` | `Stance = Affirmation \| Refutation`. `argument`는 답변의 마지막 표시 블록을 고른다: `lean`·`lean4`는 증명, `refutation`은 반증. 명제를 뽑는 `extract`는 `refutation` 블록을 보지 않는다 |
| `Reasoning.Request.prove` | 규칙 한 줄 추가: 명제가 거짓이면 블록 표시를 `refutation`으로 하고 `¬ (명제)`의 증명 전술을 넣는다. 재시도 요청문은 이전 시도를 그 표시 그대로 보여 준다 |
| `Reasoning.Inquiry` | `Fails Statement Proof` 추가 |
| `Reasoning.Verification` | `Checking`에 `stance`. 결과 `Refuted {statement, proof, axioms}`. 판정(`Policy.judge`)·금지 토큰·시도 횟수는 증명과 같다. 한 주장 안에서 반증이 거부된 뒤 증명으로(또는 그 반대로) 바꿔 시도할 수 있다 |
| `LeanProtocol.assemble` | `theorem claim :` 아래에 `¬ (` · 명제(한 단계 더 들여쓰기) · `)`를 놓는다. 본문 줄 번호 계산은 같은 함수를 쓴다 |
| `Kernel.VerificationActivity` | `Refuted {statement, axioms}` |
| 화면 | `✘ Refuted · 명제 · Lean checked a proof of the negation · 공리`(굵은 밝은 노랑). `/proof`는 `¬ (명제)`와 그 증명을 보여 준다 |

- 명제는 여전히 하네스가 소유하고(D12) 사용자가 승인한 것(D13)이므로, `¬ (명제)`도 하네스가 조립한다. 에이전트는 무엇을 부정할지 고르지 못한다.
- `Refuted`는 **승인한 명제**가 거짓이라는 뜻이다. 형식화가 주장과 어긋났다면(예: 주장은 참인데 명제를 너무 강하게 옮김) 반증된 것은 명제이지 주장이 아니다. 승인 단계가 이 차이를 막는 유일한 장치다.
- 확인: `reasoning-test` 70건, `protocol-test` 103건, `application-test` 22건, `presentation-test` 76건, `lean-test` 15건(Mathlib 지정 시 20건). 실제 Lean으로 참인 명제의 반증이 거부되는 것, 가짜 런타임(`FAKE_SCENARIO=refute`)과 실제 Claude 계정으로 "모든 자연수는 짝수"가 첫 시도에 `Refuted`가 되는 것을 확인했다.
- 하지 않은 것: 반례 값 자체를 따로 뽑아 보여 주기. 참도 거짓도 증명하지 못한 경우의 구분(지금처럼 `Unverified`).

### 14.13 일반 대화의 자동 검사 (`Lean-checked`)

일반 대화에서도 답변에 든 수학적 주장을 Lean으로 검사한다. 기본 모드는 추가 턴을 쓰지 않는다. `/verify ask`로 바꾸면 블록이 없는 답에 한 번 되묻는다(14.14).

**흐름**

1. 턴마다 시스템 프롬프트 끝에 지시문(`Audit.instruction`)을 붙인다: 답이 Lean 4로 쓰고 증명할 수 있는 명제에 기대면, 답 끝에 `claim` 표시 블록을 최대 3개 붙인다. 블록은 명제, `:= by` 한 줄, 증명 전술 순서다.
2. 답이 끝나면 하네스가 블록을 뽑아(`Audit.assertions`) 각각 `/prove`와 같은 정책(금지 토큰, 길이)과 같은 판정(공리 목록)으로 검사한다. 재시도는 없다.
3. 결과를 답 아래에 한 줄씩 보인다: `✔ Lean-checked · 명제 · 공리` 또는 `✘ Not checked · 명제`와 사유.

| 위치 | 내용 |
| --- | --- |
| `Reasoning.Audit` | 지시문, `Assertion {statement, proof}`, `assertions`(블록 추출, 최대 3개), `examine`(정책 통과 시 `Inquiry.Holds`), `finding`(보고 → 활동) |
| `Reasoning.Draft.fenced` | 표시 붙은 블록 전체를 돌려주는 공통 함수. 기존 `extract`·`argument`도 이것을 쓴다 |
| `Kernel.VerificationActivity` | `Checked {statement, axioms}`, `Unchecked {statement, reason}`, 단계 `Auditing` |
| `Application.Contexts.TakeCheckedTurn` | 지시문을 붙여 턴을 돌리고, 답의 블록을 `Verifier`로 검사해 이벤트로 알린다. 대화 기록에는 지시문이 남지 않는다. 검증기 실패는 `Status`로 알리고 답은 그대로 둔다 |
| `Infrastructure.SystemPrompt.attach` | 프로필의 `system-prompt.md`와 턴이 가진 지시문을 **합친다**(전에는 덮어썼다) |
| 화면·명령 | `/verify ask\|on\|off`(기본 `on`, 14.14). `App.SendTurn`이 켜짐 여부를 싣는다 |
| 조합 루트 | Lean은 블록이 처음 나올 때 준비한다(`lazyVerifier`). 블록이 없는 답은 Lean을 건드리지 않는다 |

**`Verified`와 `Lean-checked`의 차이**

- `/prove`의 `Verified`: 사용자가 명제를 승인했다(D13). 주장 → 명제의 고리를 사람이 확인했다.
- 자동 검사의 `Lean-checked`: **명제를 고른 것도 모델이다.** Lean이 보증하는 것은 화면에 보이는 그 명제가 참이라는 것뿐이고, 그 명제가 답의 주장을 제대로 옮겼는지, 답의 나머지가 맞는지는 보증하지 않는다. 그래서 표시를 다르게 하고 명제를 항상 함께 보여 준다.
- 모델은 쉬운 명제만 골라 붙일 수 있고, 블록을 아예 생략할 수도 있다. 하네스는 이를 강제하지 못한다. **검사 표시가 없다는 것은 "틀렸다"가 아니라 "검사하지 않았다"다.**

**확인 (2026-12-04, 실제 계정)**

| 런타임 | 질문 | 결과 |
| --- | --- | --- |
| Claude | 두 홀수의 합은 짝수인가(두 문장으로) | `Lean-checked` |
| Claude | 프랑스의 수도 | 블록 없음, 검사 없음 |
| Claude + Mathlib | 산술평균 ≥ 기하평균 | `Lean-checked` (`Real.sqrt (a * b) ≤ (a + b) / 2`) |
| Antigravity | 두 홀수의 합은 짝수인가(두 문장으로) | `Lean-checked` |
| Codex | 두 홀수의 합은 짝수인가 | `Lean-checked` |
| Codex | 같은 질문 + "두 문장으로" | **블록을 붙이지 않음**(지시문에 "길이 제한에 포함되지 않는다"를 넣은 뒤에도 같음) |
| Codex | 연속한 두 자연수의 곱은 짝수인가 | `Not checked`(코어 Lean에 없는 Mathlib 이름을 씀) |

- 테스트: `reasoning-test` 81건(`audit` 10건), `application-test` 29건(`checked turn` 6건), `presentation-test` 77건, `lean-test` 16건(Mathlib 지정 시 21건), `infrastructure-test` 87건. 가짜 런타임 시나리오 `FAKE_SCENARIO=claims`로 가상 터미널에서 `Lean-checked`와 `Not checked`가 함께 뜨는 것을 확인했다.
- 구현 중 찾은 결함: 지시문이 런타임에 전달되지 않았다(`SystemPrompt.attach`가 덮어씀). 가짜 런타임은 지시문과 무관하게 블록을 내므로 테스트로는 드러나지 않았고 실제 Claude로 돌려서 발견했다. 회귀 테스트를 넣었다.

**한계와 하지 않은 것**

- Codex는 스레드를 열 때만 지시문을 받는다. 세션 도중 `/verify`를 바꾸면 Codex에서는 새 세션부터 반영될 수 있다(확인하지 않음).
- 실패한 블록을 되먹여 고치게 하지 않는다. `Not checked`인 주장을 제대로 따지려면 `/prove`를 쓴다.
- 반증은 하지 않는다. 증명이 거부됐다고 주장이 거짓인 것은 아니다.
- 답변 본문에 `claim` 블록이 그대로 보인다. 숨기거나 접지 않았다.
- 지시문이 모든 턴의 프롬프트에 붙으므로 턴마다 토큰이 조금 더 든다.

### 14.14 블록이 없을 때 되묻기 (`/verify ask`)

14.13은 모델이 블록을 생략하면 아무것도 검사하지 못했다(Codex가 길이 제약 아래에서 생략). 답에 `claim` 블록이 하나도 없으면 `/verify ask` 모드에서는 하네스가 같은 세션에서 **한 번** 되묻는다.

| 모드 | 동작 |
| --- | --- |
| `/verify on` (기본) | 답의 블록만 검사한다. 추가 턴 없음 |
| `/verify ask` | 답의 블록을 검사하고, 블록이 없으면 되물어 받은 블록을 검사한다 |
| `/verify off` | 지시문도 붙이지 않고 검사도 하지 않는다 |

- 되묻는 요청문(`Audit.inquiry`): 앞선 답이 Lean 4로 쓰고 증명할 수 있는 명제에 기대면 블록만 답하고, 아니면 정확히 `none`이라고 답하라. 블록 형식과 예시를 다시 싣는다.
- 되묻는 턴은 화면에 글을 내지 않는다(`Text`·`Tool` 이벤트를 버린다). 상태 줄만 "Asking for the claims behind the answer"로 바뀌고, 결과가 있으면 검사 줄이 뜬다. `none`이면 아무것도 뜨지 않는다.
- 되묻는 턴에서 에이전트가 내는 요청(도구·명령 등)은 묻지 않고 거절한다. 원래 답의 턴은 평소처럼 사용자에게 묻는다.
- 되묻는 턴도 대화 기록에 남긴다. 런타임이 턴마다 세션 식별자를 바꿀 수 있어서, 남기지 않으면 다음 턴이 옛 세션으로 이어진다. 화면에 보이는 답(`Completion`)은 첫 턴의 것이다.
- 되묻는 턴이 실패하면 `Status`로 알리고 답과 세션은 그대로 둔다.

**비용**: 블록 없는 답마다 턴이 하나 더 든다. 수학과 무관한 대화는 모두 여기에 해당하므로 그런 대화에서는 턴 수가 두 배가 된다. 그래서 기본값은 `on`이고, `ask`는 사용자가 고른다.

**확인 (2026-12-04, 실제 계정)**

| 런타임 | 질문 | 결과 |
| --- | --- | --- |
| Codex | 두 홀수의 합은 짝수인가(두 문장으로). 14.13에서 블록을 생략했던 경우 | 되물은 뒤 `Lean-checked` |
| Codex | 프랑스의 수도 | 되물음, 검사 줄 없음 |
| Claude | 프랑스의 수도 | 되물음, 검사 줄 없음 |

- 테스트: `application-test`의 `checked turn` 11건(같은 세션으로 되묻는지, 되묻는 턴의 글이 화면에 안 나가는지, 요청이 거절되는지, `none`, 실패, 블록이 이미 있으면 되묻지 않는지), `reasoning-test` 82건.
- 하지 않은 것: 되물음에 든 시간과 토큰 측정. Antigravity로 되묻기 확인. 되물은 답이 `none`도 블록도 아닐 때의 별도 처리(지금은 블록이 없으면 조용히 끝난다).
- 남는 한계: 되물어도 명제를 고르는 것은 여전히 모델이다. `Lean-checked`의 의미(14.13)는 달라지지 않는다.

### 14.15 코드에 대한 주장: 정의를 포함하는 `/prove`

수학 밖의 주장 가운데 **순수 함수의 성질**을 다룬다. Lean은 Lean으로 쓴 것만 증명하므로, 에이전트가 코드를 Lean 정의로 옮기고 그 정의에 대한 명제를 증명한다.

**보증 범위**: Lean이 보증하는 것은 "승인한 Lean 정의가 그 성질을 만족한다"까지다. 정의가 원래 코드와 같은지는 보증하지 않는다. 그 고리는 사용자의 승인뿐이고(D13의 확장), 결과 줄에 항상 `about the Lean definitions you confirmed, not the original code`를 붙인다.

| # | 결정 | 근거 |
| --- | --- | --- |
| D20 | **정의도 하네스가 소유한다.** 에이전트는 형식화 단계에서 `definitions` 블록과 `lean` 블록(명제)을 내고, 승인 뒤에는 정의를 바꿀 수 없다. 증명 요청문은 정의를 보여 주기만 한다. | D12와 같다. 증명이 막힐 때 정의를 쉬운 것으로 바꾸는 것을 막는다. |
| D21 | 정의에는 **별도의 허용 목록**을 쓴다. `def`·`abbrev`·`structure`·`inductive`·`class`·`instance`·`deriving`·`mutual`·`end`만 풀고 나머지 금지 토큰은 그대로다. | `theorem`·`axiom`·`sorry`·`partial`·`unsafe`·`implemented_by`·`opaque`·`notation`·`set_option`·`#명령`이 계속 막힌다. `partial`이 막히므로 모든 함수의 종료성을 Lean이 확인한다. |
| D22 | 자동 검사(14.13)에는 **넣지 않는다.** | 승인 없이 정의까지 모델이 고르면 실제 코드보다 쉬운 모델을 만들어 통과시켜도 `Lean-checked`가 뜬다. |

| 위치 | 내용 |
| --- | --- |
| `Reasoning.Definitions` | 값 객체. `admit`은 `Policy.examineWith Policy.definitionWords`(상한 16 KiB) |
| `Reasoning.Statement` | 명제가 자기 정의를 지닌다: `define`, `definitions`. `toText`는 명제만 돌려준다. 그래서 상태 머신·`Inquiry`·결과 타입은 바뀌지 않았다 |
| `Reasoning.Draft.definitions` | 답변의 마지막 `definitions` 블록 |
| `Reasoning.Request` | 형식화 요청문에 정의 블록 규칙(허용 키워드, 전함수, 충실한 번역). 증명 요청문은 정의를 "이미 범위에 있고 바꿀 수 없다"며 보여 준다 |
| `Reasoning.Verification` | 형식화 답에서 명제와 정의를 함께 받아들인다. 정의가 정책에 걸리면 형식화 재시도 |
| `LeanProtocol.assemble` | `import` 줄 → 정의 → `#check` 또는 `theorem claim`. `Source`에 `preludeLine`·`preludeLength`. 정의 안의 진단은 정의 기준 줄 번호와 `in the definitions:` 머리말로 환산한다 |
| `Interaction.StatementApproval` | `definitions :: Maybe Text` 추가. 대화상자가 정의를 명제 위에 보이고 질문이 "Do these definitions and this statement say what you meant?"로 바뀐다 |
| `VerificationActivity` | `Verified`·`Refuted`에 `modelled :: Bool` |
| `/proof` | 정의, 명제, 증명을 함께 보여 준다 |

판정은 그대로다. `#print axioms claim`이 정의가 의존하는 공리까지 따라가므로 정의 쪽에서 들어온 공리도 허용 목록 검사에 걸린다.

**확인**

- 실제 Lean(`lean-test`): 삽입 정렬의 `place`가 길이를 1 늘린다는 성질이 검증되고, "정렬 결과는 입력과 같다"는 거짓 성질이 반증된다. 종료하지 않는 정의(`def loop n := loop (n + 1)`)는 형식 검사에서 `in the definitions:` 진단으로 걸린다.
- 실제 Claude 계정(2026-12-04):

| 주장 | 정의 | 결과 |
| --- | --- | --- |
| Haskell `rev`가 `rev (rev xs) = xs`를 만족한다 | 원본과 같은 모양의 `def rev` | 첫 시도에 `Verified` |
| Haskell `dedup`이 리스트 길이를 바꾸지 않는다 (거짓) | 종료성을 위해 **연료 인자를 넣은** `dedupFuel`과 `dedup` | 첫 시도에 `Refuted` |

두 번째 경우가 이 경로의 한계를 보여 준다. 원본은 구조적 재귀가 아니라서 모델이 연료를 쓰는 다른 모양으로 옮겼다. 반증된 것은 그 Lean 정의이고, 원본과 같은 함수인지는 대화상자에서 사람이 판단했어야 한다(시험에서는 스크립트가 승인했다).

- 테스트: `reasoning-test` 91건(`definitions` 5건 등), `protocol-test` 105건, `lean-test` 18건(Mathlib 지정 시 23건), `presentation-test` 77건. 가짜 런타임 시나리오 `FAKE_SCENARIO=model`.

**한계와 하지 않은 것**

- 코어 Lean에 이미 있는 이름(`insert`, `sort` 등)으로 정의하면 모호성 오류가 난다. 요청문에 따로 알리지 않았고, 형식 검사 오류가 에이전트에게 돌아가 다시 시도하게 될 뿐이다.
- `instance`를 허용하므로 정의가 `+` 같은 표기의 뜻을 바꿀 수 있다. 승인 대화상자에 그대로 보이지만 놓치기 쉽다.
- 입출력, 가변 상태, 동시성, 성능, 부동소수점, 정수 넘침은 대상이 아니다.
- 정의에 대한 반례 탐색(2단계)과 실제 코드와 모델의 비교 실행(3단계)은 하지 않았다.
- 같은 두 주장을 Codex와 Antigravity로도 돌렸다(2026-12-04, 코어 Lean):

| 런타임 | `rev (rev xs) = xs` (참) | `dedup`은 길이를 바꾸지 않는다 (거짓) |
| --- | --- | --- |
| Claude | 첫 시도에 `Verified` | 첫 시도에 `Refuted` (연료 인자를 쓴 정의) |
| Antigravity | 첫 시도에 `Verified`, 공리 없음 (다형 `rev {α}` 정의, 보조 사실을 증명 안에서 직접 세움) | `Refuted` (`termination_by`·`decreasing_by`로 종료성을 증명한 정의) |
| Codex | 정의는 원본과 같았으나 **3회 모두 증명 실패 → `Unverified`** (코어 Lean에 없는 `List.reverseRecOn` 등을 씀) | 정의 없이 "이 등식을 만족하는 모든 함수 `dedup`에 대해…"라는 명제로 옮겼고, 반증을 시도하지 않고 증명만 3회 실패 → `Unverified` |

  Codex의 두 경우 모두 하네스는 틀린 증명을 통과시키지 않았다. 참인 성질이 `Unverified`로 남은 것은 모델의 증명 능력 문제이고, `Unverified`가 "거짓"을 뜻하지 않는다는 점이 여기서도 드러난다. 같은 코드를 세 런타임이 서로 다른 모양(연료, `termination_by`, 함수에 대한 전칭)으로 옮겼다는 것도 승인 단계가 왜 필요한지 보여 준다.
- `/prove`는 한 줄 입력이라 긴 코드를 주장에 넣기 어렵다(주장 상한 4 KiB).

## 15. 확장 설계: 코딩 작업의 검사

14절은 수학적 주장을 Lean으로 검사한다. 15절은 같은 원칙("모델의 말 대신 기호 검사기의 판정을 보인다")을 코딩 작업에 적용한다. 파일을 고치고 명령을 실행하는 일은 이미 런타임(Claude Code, Codex, Antigravity)이 하므로 다시 만들지 않는다. 빠져 있던 것은 그 결과에 대한 검사다. 세 단계로 나누었고 1·2단계를 구현했다.

| 단계 | 내용 | 상태 |
| --- | --- | --- |
| 1 | 하네스가 프로젝트의 검사 명령(빌드·테스트)을 직접 실행해 판정을 보인다 | 구현 (15.1) |
| 2 | 성질 주장을 실제 코드에 대한 속성 테스트로 실행한다(반례 탐색) | 구현 (15.2) |
| 3 | Lean 정의와 실제 함수를 같은 입력으로 비교해 14.15의 증명을 실제 코드와 잇는다 | 하지 않음 |
| 보강 | 도구가 파일에 미치는 영향을 추적해 검사 시점을 정하고, 실패한 검사를 횟수 상한이 있는 수리 루프로 되먹인다 | 구현 (15.3) |

### 15.1 1단계: 프로젝트 검사 (`/check`)

**결정**

| # | 결정 | 이유 |
| --- | --- | --- |
| D23 | 검사 명령은 **사용자가 `/check 명령`으로 정한다.** 에이전트의 답이나 도구 출력에서 가져오지 않는다. | 모델이 명령을 고르면 `true`를 골라 통과시킬 수 있다. D12(명제는 하네스가 소유)와 같은 이유다. |
| D24 | 명령은 **셸 없이** 실행한다. 공백으로 나눈 첫 낱말이 프로그램, 나머지가 인자다. | 따옴표·파이프·치환의 해석을 없앤다. 복잡한 검사는 스크립트 파일로 만들어 그 경로를 준다. |
| D25 | 판정은 **종료 상태만으로** 낸다. 0이면 `Passed`, 그 밖이면 `Broken`, 제한 시간(기본 600초)을 넘기면 `Overran`. 출력은 판정에 쓰지 않고 실패 때 끝 20줄만 보인다. | 출력 해석은 도구마다 다르고 속기 쉽다. |
| D26 | 자동 실행은 **파일을 바꿨을 수 있는 도구가 하나라도 완료된 턴 뒤**에만 한다(15.3의 D36·D37). 판단은 `App.update`(순수)가 하고, 턴 작업이 끝났다는 `Finished` 메시지에서 새 작업으로 시작한다. | 대화만 한 턴마다 테스트를 돌리지 않는다. 턴과 검사를 별개 작업으로 두어, 검사를 Ctrl-C로 취소해도 턴 결과(세션 ID)가 남는다. |
| D27 | 실패한 검사의 출력은 **다음 메시지 하나에만** 앞에 붙여 에이전트에게 보낸다. 화면과 질문 이력에는 사용자가 친 글만 남기고, 붙였다는 알림을 띄운다. | 하네스가 띄운 결과는 런타임의 대화에 없으므로, 붙이지 않으면 에이전트는 무엇이 실패했는지 모른다. 기본으로는 고치는 턴을 자동으로 돌리지 않는다. 사용자가 다음 말을 정한다(`/repair`로 켜면 15.3의 루프가 돈다). |
| D28 | 검사 명령은 **격리 없이 사용자 권한으로** 실행한다. 명령을 정할 때 그 사실을 알린다. | 빌드 도구는 홈 디렉터리의 캐시와 네트워크를 쓰므로 Lean용 격리(D19)를 그대로 쓸 수 없다. 아래 한계 참고. |

**구조**

| 위치 | 내용 |
| --- | --- |
| `Kernel.VerificationActivity` | `Stage`에 `Testing`. 결과 `Passed {command, seconds}`·`Broken {command, status, seconds, output}`·`Overran {command, seconds}` |
| `Reasoning.ProjectCheck` (순수) | 값 객체 `Command`(`admit`: 비어 있지 않음, 512자 이하, 제어 문자 없음), `Run {ending, seconds, output}`, `verdict`(끝 20줄, 줄당 200자, ANSI 이스케이프와 제어 문자 제거), `briefing`(에이전트에게 보낼 보고), `attach` |
| `Application.Roles.Checker` | `Checker m = {run :: Command -> m (Either Error Run)}` |
| `Application.Contexts.CheckProject` | 진행 알림 → 실행 → 판정 이벤트. 실행하지 못한 경우(프로그램 없음 등)는 판정이 아니라 오류다 |
| `Infrastructure.ProjectCheck` | 작업 디렉터리에서 프로세스를 띄워 표준 출력과 표준 오류를 줄 단위로 모으고(최근 80줄만 보관) 종료 상태와 걸린 시간을 돌려준다. 제한 시간을 넘기거나 취소하면 프로세스 그룹을 정리한다 |
| `Presentation.Command` | `/check 명령`(설정), `/check`(지금 실행), `/check off`(해제) |
| `Presentation.App` | 모델에 `check`·`touched`·`owed`·`briefing`(지금은 `Model.inspection`의 `check`·`alteration`·`due`·`briefing`, 8장 참고). 액션 `RunCheck`, 메시지 `CheckFinished`. `SendTurn`이 붙일 보고를 따로 싣고 `Main`이 `attach`로 합친다 |

화면 표시:

```
✔ Check passed · cabal test all · 41s · run by the harness
✘ Check failed · cabal test all · exit status 1 · 12s · run by the harness
  (출력의 끝 20줄)
✘ Check did not finish · cabal test all · stopped after 600s
```

**확인**

- 테스트: `reasoning-test` 99건(`project check` 8건), `application-test` 37건(3건), `infrastructure-test` 92건(실제 프로세스로 5건: 성공, 실패와 두 출력 흐름, 작업 디렉터리, 시간 초과, 없는 프로그램), `presentation-test` 84건.
- 가짜 런타임으로 TUI를 가상 터미널에서 돌려 확인했다(2026-12-04): 도구를 쓴 턴 뒤 자동 실행과 `Check passed`, 실패 시 출력 표시, 다음 메시지에 보고가 붙어 런타임에 전달됨(가짜 런타임이 받은 사용자 메시지로 확인), 시간 초과, 없는 프로그램의 오류.
- 실제 Claude 계정으로 한 번 돌렸다(2026-12-04). 임시 디렉터리에 버그가 있는 `calc.py`(`mean`이 `len - 1`로 나눔)와 `test.py`를 두고 `/check python3 test.py`로 정했다. `/check` → `Check failed`(단언 오류 출력) → "mean 함수를 고쳐줘. 테스트를 직접 실행하지는 마"를 보내자 실패 보고가 붙어 전달됐고, Claude는 `Read`·`Edit`만 써서 한 줄을 고친 뒤 "통과 여부는 확인되지 않았습니다"라고 답했다. 턴이 끝나자 하네스가 검사를 돌려 `Check passed`를 냈다. `Edit` 승인은 시험 스크립트가 눌렀다. 실제 빌드 도구(`cabal test` 등)를 쓰는 큰 프로젝트로는 돌리지 않았다.
- 같은 흐름을 Codex와 Antigravity로도 돌렸다(2026-12-04). 세 런타임 모두 `Check failed` → 보고가 붙은 수정 요청 → 턴 뒤 자동 검사 → `Check passed`로 끝났고, 테스트 파일은 바뀌지 않았다.

| 런타임 | 수정 방법 | 승인 대화상자 | 턴 뒤 자동 검사 |
| --- | --- | --- | --- |
| Claude | `Read`, `Edit` 도구 | `Edit` 1회 | `Check passed` |
| Codex (`/sandbox workspace-write`) | 셸 명령 2개(`sed`로 읽기, `python3 -c`로 치환) | 명령 2회 | `Check passed` |
| Antigravity | 파일 도구(`File calc.py`, `File test.py`) | **없음** | `Check passed` |

  Antigravity는 승인 요청 없이 파일을 고쳤다. 이 경우 사람이 보지 않은 변경이 곧바로 검사 명령으로 실행된다(D28의 한계가 실제로 드러나는 경우다). Codex는 기본 샌드박스(`read-only`)에서는 파일을 쓸 수 없어 `workspace-write`로 바꾸고 돌렸다.

**한계**

- **격리가 없다(D28).** 검사를 켜면 에이전트가 고친 코드가 사용자 확인 없이 테스트로 실행된다. 편집 자체는 런타임의 승인 정책을 거치지만, 승인 방식이 느슨하면(`acceptEdits`, `bypassPermissions` 등) 사람이 보지 않은 코드가 사용자 권한으로 실행된다. 신뢰하지 않는 저장소에서는 켜지 않는 것이 맞다.
- **"테스트 통과"는 증명이 아니다.** 테스트가 다루는 경우에 대해서만 말한다. 그래서 `Verified`와 다른 표기를 쓴다. 에이전트가 테스트 자체를 지우거나 약하게 고쳐도 `Check passed`가 뜬다. 무엇이 바뀌었는지는 사용자가 봐야 한다.
- "도구가 완료된 턴"은 "파일이 바뀐 턴"의 근사였다. 15.3에서 도구가 파일에 미치는 영향을 싣도록 바꿔, 읽기만 한 턴 뒤에는 돌지 않는다. 런타임이 도구 이벤트를 보내지 않으면 여전히 돌지 않는다.
- 셸이 없으므로(D24) `cabal build && cabal test` 같은 명령은 쓸 수 없다.
- 명령은 세션 동안만 유지된다. 다음 실행 때 다시 정해야 한다.
- `/prove` 뒤에는 돌지 않는다(검증 턴은 도구를 쓰지 않는다).

### 15.2 2단계: 실제 코드에 대한 반례 탐색 (`/property`)

14.15의 `/prove`는 코드를 Lean 정의로 옮겨 증명하므로, 보증하는 대상이 원본 코드가 아니라 옮긴 정의다. `/property 주장`은 반대쪽을 맡는다. 증명은 못 하지만 **실제 코드를 직접 호출해** 반례를 찾는다.

흐름: 에이전트가 주장에 대한 속성 테스트 프로그램을 쓴다 → 사용자가 프로그램 전문을 읽고 승인한다 → 하네스가 파일로 저장해 실행하고 종료 상태와 표식으로 판정한다 → 파일을 지운다.

**결정**

| # | 결정 | 이유 |
| --- | --- | --- |
| D29 | 실행 방법은 **사용자가 `/runner 확장자 명령`으로 정한다**(예: `/runner py python3`). 파일 이름은 하네스가 `haskell-agent-property.<확장자>`로 고정하고, 확장자는 영숫자 8자 이하만 받는다. | 언어에 묶이지 않게 한다. 에이전트가 파일 이름이나 명령을 고르지 못하게 한다(D23과 같다). |
| D30 | 프로그램은 **실행 전에 전문을 승인**받는다. 화면보다 길면 끝까지 넘겨 본 뒤에만 승인할 수 있다(기존 대화상자 규칙). 승인된 글자 그대로가 실행된다. | 승인이 두 가지를 겸한다. 테스트가 주장과 같은 뜻인지, 그리고 사용자 권한으로 실행해도 되는 코드인지. |
| D31 | 판정은 종료 상태와 표식으로 낸다. 0이면 `Unrefuted`, 0이 아니고 `COUNTEREXAMPLE`로 시작하는 줄이 있으면 `Countered`, 0이 아닌데 표식이 없으면 `Untested`(테스트 자체가 깨진 것으로 본다). 시간 초과도 `Untested`다. | 가져오기 오류나 문법 오류를 반례로 잘못 표시하지 않는다. 통과한 실행이 표식을 찍어도 반례가 아니다. |
| D32 | 초안을 쓰는 턴은 **보통 턴**이다. 도구 요청은 사용자의 승인 정책을 따른다. | 실제 코드를 읽어야 테스트를 쓸 수 있다. `/prove`의 "도구 자동 거절"(14.10의 11번)은 여기 적용하지 않는다. |
| D33 | 한 번만 시도한다. 깨진 테스트를 에이전트에게 돌려보내 고치게 하지 않는다. | 다시 쓰면 다시 승인해야 한다. 사용자가 `/property`를 다시 치는 것으로 충분하다. |
| D34 | 파일은 **배타적으로 만들고**(이미 있으면 거절) 실행이 끝나면 지운다. 취소·시간 초과에도 지운다. | 사용자 파일을 덮어쓰지 않고 저장소에 흔적을 남기지 않는다. |
| D35 | 반례는 15.1의 실패 보고와 같은 방식으로 다음 메시지 하나에 붙여 보낸다. | 에이전트가 반례를 알고 고칠 수 있게 한다. |

**구조**

| 위치 | 내용 |
| --- | --- |
| `Kernel.VerificationActivity` | `Stage`에 `Composing`·`Reviewing`·`Probing`. 결과 `Unrefuted {claim, seconds, output}`·`Countered {claim, seconds, output}`·`Untested {claim, reason, output}` |
| `Chat.Interaction` | `PropertyApproval {claim, invocation, program}` |
| `Reasoning.PropertyTest` (순수) | `Runner`·`Program` 값 객체, 요청문 `request`, 마지막 `property` 블록을 꺼내는 `extract`, `verdict`, `briefing` |
| `Application.Roles.Prober`, `Contexts.TestProperty` | 초안 턴 → 블록 추출 → 승인 → 실행 → 판정 이벤트. 블록이 없으면 대화상자 없이 `Untested` |
| `Infrastructure.PropertyTest` | 파일을 0600으로 배타 생성하고 15.1의 실행기로 돌린 뒤 지운다 |
| `Presentation` | `/runner`, `/property`, 승인 대화상자("Does this test check what you meant, and is it safe to run?"), 결과 표시 |

화면 표시:

```
✔ No counterexample found · 주장 · 2s · by the test you confirmed, not a proof
✘ Counterexample · 주장 · 0s · run by the harness
  COUNTEREXAMPLE: ...
✘ Not tested · 주장
  이유
```

**확인**

- 테스트: `reasoning-test` 110건(`property test` 11건), `application-test` 43건(6건), `infrastructure-test` 96건(실제 프로세스로 4건: 작업 디렉터리에서 실행 후 삭제, 종료 상태 유지, 기존 파일 보존, 시간 초과 후 삭제), `presentation-test` 87건. 가짜 런타임 시나리오 `FAKE_SCENARIO=property`·`property-counter`로 TUI 흐름을 확인했다.
- 실제 Claude 계정(2026-12-04), `/runner py python3`, 대상은 `def mean(values): return sum(values) / len(values)`:

| 주장 | 결과 |
| --- | --- |
| `mean`은 비어 있지 않은 정수 리스트에 대해 항상 `min` 이상 `max` 이하를 돌려준다 | `Counterexample`: `values=[-9007199254740993]` → `-9007199254740992.0` (2^53을 넘는 정수가 부동소수점으로 바뀌며 범위를 벗어남) |
| `mean`은 어떤 정수 리스트를 주어도 예외를 일으키지 않는다 | `Counterexample`: `values=[]` → `ZeroDivisionError` |

  첫 번째 주장은 수학적으로는 참이라 Lean 모델로 옮겼다면 `Verified`가 나왔을 것이다. 실제 코드에서는 거짓이다. 모델과 실제 코드의 차이를 이 경로가 잡는다는 것을 보여 준다. 두 실행 모두 파일은 남지 않았다. 승인은 시험 스크립트가 눌렀다(스크립트가 대화상자를 끝까지 넘기지 않았을 때는 승인이 받아들여지지 않고 거절로 끝났다).

**한계**

- **`No counterexample found`는 약하다.** 테스트를 쓴 것이 에이전트다. 아무것도 검사하지 않는 테스트도 통과한다. 승인할 때 읽는 것이 유일한 방어다. 표시에 "not a proof"를 넣었다.
- **`Counterexample`도 프로그램의 출력이다.** 표식을 찍고 0이 아닌 상태로 끝나면 반례로 표시된다. 반례가 진짜인지는 출력에 찍힌 입력으로 직접 확인할 수 있다.
- **격리가 없다(D28과 같다).** 에이전트가 쓴 프로그램이 사용자 권한으로 실행된다. 승인 대화상자가 그 사실을 적는다.
- 입력 생성, 반복 횟수, 난수 씨앗은 요청문으로 부탁할 뿐 하네스가 강제하지 않는다.
- 초안 턴에서 에이전트가 도구로 무엇을 하는지는 런타임의 승인 정책에 달렸다. 실제 실행에서 Claude는 승인 요청 없이 `Read`나 `Bash`를 한 번 썼다(읽기 전용 명령으로 보이나 입력은 화면에 남지 않았다).
- 주장은 한 줄(4 KiB)이다. Codex와 Antigravity로는 돌리지 않았다.
- 3단계(Lean 정의와 실제 함수의 비교 실행)는 하지 않았다.

### 15.3 변경 추적과 자동 수리 루프 (`/repair`)

15.1의 두 한계를 다룬다. 하나는 하네스가 턴이 무엇을 바꿨는지 몰라서 "도구가 완료된 턴"을 "파일이 바뀐 턴"의 근사로 썼다는 것이고, 다른 하나는 검사가 실패해도 다음 말을 사용자가 정해야 해서 신경(에이전트)과 기호(검사) 사이의 루프가 닫히지 않았다는 것이다(D27). `/prove`에는 있던 "거부 → 되먹임 → 재시도" 구조(14.5)를 코딩 작업에도 둔다.

**결정**

| # | 결정 | 이유 |
| --- | --- | --- |
| D36 | 도구 활동이 **파일에 미치는 영향**을 싣는다: `Inspects`(읽기만) · `Edits [경로]`(이 파일들을 바꿈) · `Unclear`(알 수 없음). 분류는 `protocol`(ACL)이 와이어의 도구 이름·종류로 한다. | 런타임마다 표현이 다르다. Claude는 도구 이름과 입력(`file_path`), Codex는 항목 종류(`fileChange`의 `changes[].path`), Antigravity는 ACP의 `kind`와 `locations[].path`다. 도메인은 세 값만 안다. |
| D37 | 모르는 것은 **바꿀 수 있다고 본다.** 셸 명령, MCP 도구, 이름을 모르는 도구는 `Unclear`이고 검사를 일으킨다. 읽기 전용으로 알려진 것만 검사를 건너뛴다. | 검사를 한 번 더 도는 것은 비용이고, 바뀐 코드를 검사하지 않는 것은 틀린 판정이다. Codex는 파일을 셸 명령(`sed`, `python3 -c`)으로 고치기도 했다(15.1). |
| D38 | 자동 수리는 **사용자가 `/repair N`으로 켠다**(1~5, 기본 꺼짐). | 수리 턴은 사용자가 시키지 않은 턴이고 코드를 고친다. D27의 기본 동작(다음 말은 사용자가 정한다)을 그대로 두고 선택으로 연다. |
| D39 | 루프의 판단은 순수 상태 머신 `Reasoning.Repair`에 둔다. 턴과 검사는 지금처럼 **별개 작업**이고, `App.update`가 작업이 끝났다는 `Finished`에서 다음 작업을 시작한다. | D26과 같다. 수리 턴이나 검사를 Ctrl-C로 취소해도 그때까지의 세션이 남는다. 조합 루트에는 판단이 없다. |
| D40 | 수리 턴이 **파일을 바꾸지 않았으면 멈춘다.** | 같은 코드에 같은 검사를 다시 돌려도 결과가 같다. D36의 영향 정보가 있어야 할 수 있는 판단이다. |
| D41 | 수리 턴은 **보통 턴**이다. 도구 요청은 승인 정책대로 사용자에게 묻는다. 요청문은 화면에 안내 한 줄로만 남고 질문 이력에 기록하지 않는다. | 코드를 고치려면 도구가 필요하다(D32와 같다). `/prove`의 도구 자동 거절은 적용하지 않는다. 하네스가 쓴 글은 사용자의 질문이 아니다. |
| D42 | 검사 출력에서 **위치(`파일:줄[:열]`)를 뽑아** 실패 보고에 함께 싣는다. 판정에는 쓰지 않는다. | 화면과 보고에는 출력의 끝 20줄만 들어가는데 컴파일러는 첫 오류를 앞쪽에 찍는다. 판정은 여전히 종료 상태만으로 낸다(D25). |

**상태 머신 `Reasoning.Repair`**

```
Resting
  ─ Broke ──▶ Mending{attempt = 1}            ; Ask{attempt = 1, limit}
Mending{attempt}
  ─ Broke ──▶ Mending{attempt + 1}            ; Ask (attempt < limit)
  ─ Broke ──▶ Resting                         ; Stop Exhausted (attempt = limit)
  ─ Fixed ──▶ Resting                         ; Stop Repaired
  ─ Stalled ▶ Resting                         ; Stop Unchanged
어느 상태에서든 Halted ─▶ Resting              ; Wait
```

| 구분 | 값 |
| --- | --- |
| 입력(`Signal`) | `Broke`(검사가 `Broken`) · `Fixed`(검사가 `Passed`) · `Stalled`(턴이 아무것도 바꾸지 않고 끝남) · `Halted`(취소, 턴 실패, 검사 시간 초과·실행 불가, 사용자 메시지, 설정 해제) |
| 출력(`Move`) | `Ask {attempt, limit}` · `Stop Outcome` · `Wait` |
| 결과(`Outcome`) | `Repaired` · `Exhausted` · `Unchanged` (모두 `attempts`를 지닌다) |

- 시도 횟수는 한 번의 수리(첫 실패부터 통과·중단까지) 안에서만 센다. 끝나면 `Resting`으로 돌아가 다음 실패는 1부터 다시 센다.
- `Overran`(시간 초과)은 수리를 일으키지 않는다. 느린 검사를 에이전트가 고칠 수 있는 경우는 드물고, 수리 턴마다 제한 시간을 다시 기다리게 된다.

**구조**

| 위치 | 내용 |
| --- | --- |
| `Kernel.ToolActivity` | `Effect`, 필드 `effect :: Maybe Effect`(이번 보고가 말하지 않으면 `Nothing`). `refine`(앞선 보고와 합치기: 경로 없는 `Edits`가 알려진 경로를 지우지 않는다), `alters`(읽기 전용으로 알려진 것만 거짓), `edited` |
| `Protocol.ClaudeProtocol` | 도구 이름으로 분류. `Edit`·`Write`·`MultiEdit`·`NotebookEdit`는 입력의 `file_path`·`notebook_path`를 경로로 쓴다. `tool_result`는 이름도 입력도 없어 `Nothing` |
| `Protocol.CodexProtocol` | 항목 종류로 분류. `fileChange`는 `changes[].path`, `webSearch`·`imageView`·`contextCompaction`·`plan`은 읽기 전용, 나머지는 `Unclear` |
| `Protocol.AntigravityProtocol` | ACP `kind`로 분류. `edit`·`delete`·`move`는 `locations[].path`, `read`·`search`·`think`·`fetch`는 읽기 전용. `kind`가 없는 갱신은 `Nothing` |
| `Presentation.ToolNames` | 도구 ID별로 이름과 영향을 기억해 뒤따르는 보고(Claude의 `tool_result`, ACP의 `tool_call_update`)를 채운다 |
| `Reasoning.Repair` | 상태 머신, `Limit`(`admit`: 1~5), 수리 요청문 `request` |
| `Reasoning.ProjectCheck` | `sites`(출력에서 위치 추출, 중복 제거, 최대 12개). `Broken`에 `sites`, `briefing`이 "Places its output points at:" 목록을 붙인다 |
| `Presentation.Command` | `/repair N`(설정), `/repair`(현재 설정), `/repair off` |
| `Presentation.App` | 모델에 `changed`(이번 턴에 고친 경로)·`mending`(설정)·`repair`(상태)·`mend`(다음에 보낼 수리). 액션 `SendRepair`. `touched`는 완료된 도구가 `alters`일 때만 참이 된다 |
| `main` | `SendRepair`는 `SendTurn`과 같은 턴 실행(`takeTurn`)을 쓰되 질문 이력에 남기지 않는다 |

흐름(작업 단위로):

```
턴 ─ TurnFinished ─ Finished ─▶ 검사 ─ Broken ─ CheckFinished ─ Finished ─▶ 수리 턴 ─ … ─▶ 검사 ─ Passed ─▶ Repaired
                                                                              └ 바꾼 것 없음 ─▶ Unchanged
```

화면 표시:

```
  └ Edit completed · calc.py
Files changed in this turn: calc.py
✘ Check failed · cabal test all · exit status 1 · 12s · run by the harness
Repair attempt 1/3: asking Claude to fix the failed check.
✔ Check passed · cabal test all · 41s · run by the harness
✔ Repaired · the check passes after 1 repair attempt by Claude
✘ Not repaired · the check still fails after 3 repair attempts; repair stopped
✘ Not repaired · repair attempt 2 changed no files; repair stopped
```

**확인**

- 테스트: `reasoning-test` 119건(`repair` 7건, `project check`에 위치 추출 2건), `protocol-test` 119건(런타임별 영향 분류 3건), `presentation-test` 97건(검사 시점, 수리 시작·통과·소진·정지·취소 8건, 영향 기억과 도구 줄 2건).
- 가짜 Claude 런타임으로 TUI를 가상 터미널에서 돌려 확인했다(2026-12-04). 검사 스크립트는 실행 횟수를 세어 세 번째에 통과하게 했고 `/repair 2`로 두었다. `Check failed` → `Repair attempt 1/2` → 검사 실패 → `Repair attempt 2/2` → `Check passed` → `Repaired … after 2 repair attempts`. 통과하지 않는 스크립트로는 두 번 시도한 뒤 `Not repaired · the check still fails after 2 repair attempts`로 멈췄고 검사는 세 번 돌았다. 수리 턴의 도구 요청을 거절하면 `changed no files`로 멈췄다. 런타임이 받은 사용자 메시지에 실패 보고, 위치 목록(`calc.py:3`), 수리 요청문이 들어 있는 것을 확인했고, 끝난 뒤 남은 프로세스는 없었다.
- **하지 않은 것**: 실제 계정(Claude·Codex·Antigravity)으로는 돌리지 않았다. 영향 분류는 녹화 픽스처와 손으로 쓴 메시지로만 검증했다. 특히 Codex `fileChange`의 `changes[].path`와 ACP의 `locations`는 실제 런타임 출력으로 확인하지 않았다. 경로를 읽지 못해도 `Edits []`로 남아 검사는 돈다.

**한계**

- **테스트 약화는 여전히 막지 못한다.** 수리 요청문이 하지 말라고 할 뿐이다. 고친 파일 목록을 보여 주지만 어느 것이 테스트인지 하네스는 모른다. 셸 명령으로 고친 파일은 목록에 나오지 않는다.
- `Unclear`인 도구(셸 명령 등)가 완료되면 실제로 바꾼 것이 없어도 검사가 돌고, 수리 턴이 명령만 실행하고 끝나도 `Stalled`로 보지 않는다. 그 경우 같은 실패에 시도 횟수를 쓴다.
- 읽기 전용 목록은 이름으로 정한 것이다. 런타임이 도구 이름을 바꾸면 `Unclear`로 떨어져 검사가 더 자주 돌 뿐 건너뛰지는 않는다. 반대로 읽기 전용이라고 적은 도구가 실제로 파일을 바꾸면 검사를 놓친다.
- 위치 추출은 문자열 규칙이다(`경로:줄[:열]`, Python 역추적). `a.ts(3,5)` 같은 다른 형식은 읽지 못하고, 경로가 저장소 밖(표준 라이브러리 등)이어도 걸러 내지 않는다.
- 수리 턴마다 사용량이 든다. 전체 제한 시간은 없고 턴(300초)과 검사(600초)의 제한이 시도마다 적용된다.
- 설정은 세션 동안만 유지된다.
