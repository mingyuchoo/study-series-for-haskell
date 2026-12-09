# haskell-agent

Claude · ChatGPT/Codex · Antigravity **구독 계정**으로 로그인하고 에이전트와 대화하는 터미널 UI(TUI) 애플리케이션이다. Haskell(GHC 9.10.3)로 작성했고, OCaml로 쓴 `ocaml-agent`를 같은 구조로 옮긴 것이다.

OAuth나 API 호출을 직접 구현하지 않는다. 각 제공자의 공식 CLI(`claude`, `codex`, `agy`)를 자식 프로세스로 띄우고, 그 표준 입출력 프로토콜(stream-json, JSON-RPC, ACP)을 해석해 로그인·모델 조회·스트리밍 대화·도구 승인을 한 화면에서 처리한다.

자세한 설계는 [docs/design.md](docs/design.md)에 있다.

## 주요 기능

| 기능 | Claude | Codex | Antigravity |
| --- | --- | --- | --- |
| 로그인 | `claude auth login`의 OAuth URL을 추출해 브라우저로 연다 | `codex app-server`의 `account/login/start` (브라우저 / 디바이스 코드) | `agy acp`의 `authenticate` (런타임이 브라우저를 직접 연다) |
| 상태 · 로그아웃 | `claude auth status --json` / `claude auth logout` | `account/read` / `account/logout` | `session/list` / `logout` |
| 모델 목록 | 고정 별칭 `sonnet` · `opus` · `haiku` | `model/list` | `session/new` 응답의 모델 목록 |
| 채팅 턴 | `claude -p --output-format stream-json …` | `thread/start` → `turn/start` | `session/new` → `session/prompt` |
| 대화 이어가기 | `--resume <session_id>` | `thread/resume` | `session/resume` |
| 도구 승인 | TUI 대화상자 | TUI 대화상자 | TUI 대화상자 |

- 제공자별 **격리 프로필**: `~/.haskell-agent/<provider>`(권한 0700)를 쓰므로 기존 CLI 프로필을 건드리지 않는다. 단, Antigravity 토큰은 `agy`가 OS 키링에 저장하므로 터미널의 `agy` 로그인과 공유된다.
- 어시스턴트 답변의 **Markdown 구문 강조**: 제목, 코드 블록·인라인 코드, 굵게·기울임, 목록 기호, 인용, 링크·URL, 구분선에 색을 입힌다. 기호(`**`, `` ` `` 등)는 지우지 않고 흐리게 표시하므로 복사한 텍스트는 원문과 같다. 모호한 표기(`2 * 3`, `snake_case`, 닫히지 않은 기호)는 강조하지 않고, 4 KiB를 넘는 한 줄은 기본색(코드 블록 안이면 코드 색) 한 가지로 그린다.
- **Org-mode 답변**: `/format org`로 바꾸면 런타임에 Org 문법으로 답하라는 지시를 붙이고, 답변을 Org 규칙(제목 `*`, `#+begin_src` 블록, `*굵게*` `/기울임/` `_밑줄_` `+취소선+` `=verbatim=` `~code~`, `[[대상][설명]]` 링크, `#+키워드`, `TODO`/`DONE`)으로 강조한다. 이미 받은 답변은 받을 때의 형식 그대로 둔다.
- 제공자별 **질문 이력**: 에이전트에 보낸 질문을 `~/.haskell-agent/<provider>/history.jsonl`에 남기고, 다음 실행 때 ↑/↓로 다시 불러온다(아래 [질문 이력](#질문-이력) 참고).
- 제공자별 **시스템 프롬프트**: `~/.haskell-agent/<provider>/system-prompt.md`가 있으면 매 턴 읽어 런타임에 넘긴다(아래 [시스템 프롬프트](#시스템-프롬프트) 참고).
- **명령 실행 Pane과 셸**: `!명령`으로 작업 디렉터리에서 명령을 실행하면 출력이 별도 Pane에 흘러나온다(화면 폭이 100칸 이상이면 오른쪽, 좁으면 아래). 실패한 명령의 출력 끝부분은 다음 메시지와 함께 에이전트에게 전달된다. 에이전트가 실행한 셸 명령과 그 출력도 같은 Pane에 쌓인다(Claude · Codex · Antigravity). `/shell`은 화면을 잠시 내려놓고 내 셸을 작업 디렉터리에서 연다(아래 [명령 실행과 셸](#명령-실행과-셸) 참고).
- 시작하면 세 제공자의 로그인 상태를 동시에 확인한다. 프로필 디렉터리는 이때 처음 만들어지며, 여러 제공자가 같은 루트를 동시에 만들어도 안전하다.
- 자식 프로세스 환경에서 API 키 계열 변수(`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY` 등)를 제거해 구독 계정 경로만 쓴다.
- 모든 작업은 제한 시간 300초 안에서 실행되고, 취소·시간 초과·종료 시 런타임의 프로세스 그룹 전체를 정리한다.

## 요구 사항

- [GHCup](https://www.haskell.org/ghcup/)으로 설치한 GHC 9.10.3과 cabal 3.16.1.0 이상
- 포맷·린트용 `fourmolu`, `hlint` (스크립트와 `make format` · `make lint`가 쓴다)
- 형식 검증용 SMT 솔버 `z3` (스크립트와 `make verify`가 쓴다. LiquidHaskell 자체는 cabal이 빌드한다)
- 쓰려는 제공자의 공식 CLI가 `PATH`에 있어야 한다: `claude`, `codex`, `agy`
- 대화형 터미널(TTY). macOS와 Linux를 지원한다(`unix` 패키지에 의존하므로 Windows는 지원하지 않는다).

## 설치 방법

```bash
make install
```

`cabal update`와 `cabal build all --only-dependencies --enable-tests --enable-benchmarks`를 실행해 의존성을 빌드한다. 버전은 `cabal.project.freeze`에 고정돼 있다.

의존성 설치부터 포맷·린트·빌드·LiquidHaskell 검증·테스트·실행까지 한 번에 하려면 스크립트를 쓴다. PowerShell 7 이상에서는 같은 일을 하는 `scripts/run.ps1`을 쓴다(옵션은 `-InstallTools` · `-SkipInstall` · `-SkipVerify` · `-SkipRun`).

```bash
scripts/run.sh
```

| 옵션 | 동작 |
| --- | --- |
| `--install-tools` | 없는 도구를 먼저 설치한다: GHC · cabal(ghcup), `fourmolu` · `hlint`(cabal), `z3`(시스템 패키지 관리자, sudo를 물을 수 있다) |
| `--skip-install` | 패키지 색인 갱신과 의존성 빌드를 건너뛴다 |
| `--skip-verify` | LiquidHaskell 검증을 건너뛴다 |
| `--skip-run` | 테스트까지만 하고 TUI를 열지 않는다 |

스크립트는 활성 GHC가 `HASKELL_AGENT_GHC`(기본 9.10.3)와 다르거나 `fourmolu` · `hlint` · `z3`가 없으면 중단한다. 의존성은 테스트와 벤치마크용까지 빌드하고, 대화형 터미널이 아니면 TUI 실행 단계를 건너뛴다. Windows에서 `run.ps1`은 `unix` 패키지가 필요 없는 패키지만 빌드·검증·테스트하고 TUI는 열지 않는다(`-Portable`로 다른 OS에서도 같은 범위로 돌릴 수 있다).

### 형식 검증 (LiquidHaskell)

순수 도메인 패키지(`kernel` · `identity` · `chat` · `reasoning`)의 `{-@ ... @-}` 정제 타입 명세를 LiquidHaskell로 검증한다. 각 패키지의 cabal 플래그 `liquid`(기본 꺼짐)가 플러그인을 켜고, `cabal.project.liquid`가 이 플래그를 켠 별도 구성을 `dist-newstyle/liquid`에 빌드하므로 일반 빌드와 릴리스 바이너리는 LiquidHaskell과 z3에 의존하지 않는다. 버전은 `cabal.project.liquid.freeze`에 고정돼 있다.

```bash
make verify
```

지금 증명하는 성질: 수리 시도 횟수는 1 이상이고 한도(1–5)를 넘지 않는다(`Reasoning.Repair`), 로그인과 턴 상태 기계의 종료 상태는 어떤 신호에도 바뀌지 않는다(`Identity.SignIn` · `Chat.Turn`), 검증을 통과한 질문 목록은 1–16개다(`Chat.Interaction`), UTF-8 폭은 1–4바이트다(`Reasoning.Policy`). GHC가 이미 패턴 완전성을 검사하므로 LiquidHaskell의 전역성 검사가 오탐을 내는 모듈은 `--no-totality`로, 종료성을 증명하지 못한 `Reasoning.ProjectCheck.plain`은 `lazy`로 표시했다.

## 실행 방법

```bash
make run
```

`haskell-agent [DIRECTORY]`로 실행한다. 표준 입출력이 TTY가 아니면 종료 코드 1로 끝난다. 실행하면 대체 화면에 전체 화면 TUI가 열린다.

에이전트가 코드를 읽고 쓰는 **작업 디렉터리**는 다음 순서로 정한다.

1. 명령줄 인자 `DIRECTORY` (`haskell-agent ~/projects/demo`)
2. 환경 변수 `HASKELL_AGENT_WORKDIR`
3. 실행한 현재 디렉터리

- 상대 경로는 실행한 디렉터리 기준이고 `~`는 홈 디렉터리다. 없는 디렉터리이거나 인자가 둘 이상이면 종료 코드 2로 끝난다. 디렉터리를 만들어 주지는 않는다.
- 실행 중에는 `/cd DIRECTORY`로 바꾼다(상대 경로는 지금의 작업 디렉터리 기준). 런타임의 세션은 디렉터리에 묶여 있으므로 바꾸면 새 세션이 시작된다. `/cd`만 치면 지금의 작업 디렉터리를 보여 준다.
- 지금의 작업 디렉터리는 화면 맨 위 헤더 끝에 항상 보인다(길면 앞부분을 `…`로 줄인다). `/cd pro`까지 치고 Tab을 누르면 디렉터리 이름이 완성된다. `.`으로 시작하는 숨은 디렉터리는 `.`을 쳤을 때만 후보에 나온다.
- 런타임 프로세스, `/check` 명령, `/property` 테스트가 모두 이 디렉터리에서 실행되고, 질문 이력의 `cwd`에도 이 값이 남는다.
- 작업 디렉터리는 시작 위치일 뿐 울타리가 아니다. 그 밖의 파일을 건드릴 수 있는지는 각 런타임의 권한 설정(`/permission`, `/sandbox`, `/mode`)이 정한다.

### Make 타깃

| 타깃 | 동작 |
| --- | --- |
| `make all` | `clean` → `format` → `lint` → `build` → `verify` → `test` |
| `make install` | 패키지 색인 갱신과 의존성 빌드 |
| `make build` | `cabal build all --enable-tests --enable-benchmarks` |
| `make verify` | LiquidHaskell로 도메인 패키지의 정제 타입 검증 |
| `make test` | `cabal test all --test-show-details=direct` |
| `make run` | TUI 실행 |
| `make format` | `fourmolu --mode inplace` |
| `make lint` | `hlint` |
| `make doc` | haddock 문서 생성 |
| `make coverage` | HPC 커버리지와 함께 테스트 |
| `make bench` | 줄바꿈 캐시·JSON 디코딩 등 성능 측정 |
| `make repl` | `cabal repl exe:haskell-agent` |
| `make clean` | 빌드 산출물 삭제 |

### 릴리스 패키지

```bash
scripts/release.sh
```

`-O2`로 릴리스 바이너리를 빌드해 `dist/`에 `.tar.gz` 번들과 `SHA256SUMS`, 그리고 설치 파일을 만든다. `--target`으로 종류를 고른다: `auto`(기본), `macos`(.pkg), `deb`, `rpm`, `linux`(.deb + .rpm), `none`(번들만). `--version`으로 버전을 지정하고, 생략하면 `packages/main/haskell-agent.cabal`의 버전을 쓴다. `--skip-verify`는 LiquidHaskell 검증을 건너뛴다.

## 사용법

일반 텍스트를 입력하고 Enter를 누르면 현재 제공자에게 메시지를 보낸다. `/`로 시작하는 줄은 명령이다.

| 묶음 | 명령 | 동작 |
| --- | --- | --- |
| Account | `/login` | 브라우저로 로그인 |
| | `/login device` | 디바이스 코드로 로그인 (Codex 전용) |
| | `/logout`, `/status` | 로그아웃, 로그인 상태 확인 |
| Provider and session | `/provider claude\|codex\|antigravity` | 제공자 전환 (새 세션 시작). `chatgpt`는 `codex`, `agy`는 `antigravity`의 별칭이다 |
| | `/new`, `/resume ID` | 새 세션, 이전 세션 이어가기 |
| | `/cd [DIRECTORY]` | 작업 디렉터리 변경 (새 세션 시작). 경로가 없으면 지금의 작업 디렉터리 표시 |
| | `/format markdown\|org` | 답변 문법과 구문 강조 방식 (새 세션 시작, 기본 `markdown`) |
| Model | `/models`, `/model [ID]` | 모델 목록, 모델 지정 (ID가 없으면 기본 모델) |
| Permissions | `/permission default\|acceptEdits\|plan\|auto\|dontAsk\|bypassPermissions` | Claude 전용: 도구 사용 승인 방식 |
| | `/approval untrusted\|on-request\|never` | Codex 전용: 명령 실행 전 승인 시점 (기본 `untrusted`) |
| | `/sandbox read-only\|workspace-write\|danger-full-access` | Codex 전용: 명령이 건드릴 수 있는 범위 (기본 `read-only`) |
| | `/mode default\|accept-edits\|auto\|plan` | Antigravity 전용: 묻지 않고 승인할 범위 (기본 `default`). `default`는 편집과 명령 전에 묻고, `accept-edits`는 작업 공간의 파일 편집을 묻지 않고, `auto`는 편집과 안전한 명령을 승인하고 되돌릴 수 없는 일만 묻고, `plan`은 실행 전에 계획부터 세운다 |
| Verification | `/verify ask\|on\|off` | 답변에 든 Lean 주장의 자동 검사. 기본은 `on`, `ask`는 블록이 없으면 되묻는다 |
| Verification | `/prove CLAIM` | 주장을 Lean 명제로 옮기고, 명제를 확인받은 뒤, 증명을 Lean으로 검사 (`lean` 필요) |
| | `/proof` | 마지막으로 검증된 명제와 증명 보기 |
| | `/runner [확장자 명령\|off]` | `/property`가 테스트를 실행하는 방법(예: `/runner py python3`) |
| | `/property 주장` | 에이전트가 실제 코드에 대한 속성 테스트를 쓰고, 확인받은 뒤, 하네스가 실행해 반례를 찾는다 |
| | `/check [명령\|off]` | 프로젝트 검사 명령 설정(예: `/check cabal test all`). 명령 없이 쓰면 지금 실행, `off`는 해제 |
| | `/repair [N\|off]` | 검사가 실패하면 에이전트에게 고치게 하고 다시 검사하기를 최대 N번(1~5) 되풀이한다. 기본은 꺼짐, 인자 없이 쓰면 현재 설정 |
| Terminal | `!명령` | 작업 디렉터리에서 명령을 `/bin/sh -c`로 실행하고 출력을 Pane에 보인다 |
| | `/shell` | 화면을 내려놓고 `$SHELL`을 작업 디렉터리에서 연다. `exit`하면 돌아온다 |
| | `/pane [auto\|off]` | 출력 Pane 숨기기 · 다시 보이기. `auto`(기본)는 명령이 실행되면 Pane을 열고, `off`는 직접 열 때까지 닫아 둔다 |
| General | `/help`, `/quit` (`/exit`) | 도움말, 종료 |
# haskell-agent

Claude · ChatGPT/Codex · Antigravity **구독 계정**으로 로그인하고 에이전트와 대화하는 터미널 UI(TUI) 애플리케이션이다. Haskell(GHC 9.10.3)로 작성했고, OCaml로 쓴 `ocaml-agent`를 같은 구조로 옮긴 것이다.

OAuth나 API 호출을 직접 구현하지 않는다. 각 제공자의 공식 CLI(`claude`, `codex`, `agy`)를 자식 프로세스로 띄우고, 그 표준 입출력 프로토콜(stream-json, JSON-RPC, ACP)을 해석해 로그인·모델 조회·스트리밍 대화·도구 승인을 한 화면에서 처리한다.

자세한 설계는 [docs/design.md](docs/design.md)에 있다.

## 주요 기능

| 기능 | Claude | Codex | Antigravity |
| --- | --- | --- | --- |
| 로그인 | `claude auth login`의 OAuth URL을 추출해 브라우저로 연다 | `codex app-server`의 `account/login/start` (브라우저 / 디바이스 코드) | `agy acp`의 `authenticate` (런타임이 브라우저를 직접 연다) |
| 상태 · 로그아웃 | `claude auth status --json` / `claude auth logout` | `account/read` / `account/logout` | `session/list` / `logout` |
| 모델 목록 | 고정 별칭 `sonnet` · `opus` · `haiku` | `model/list` | `session/new` 응답의 모델 목록 |
| 채팅 턴 | `claude -p --output-format stream-json …` | `thread/start` → `turn/start` | `session/new` → `session/prompt` |
| 대화 이어가기 | `--resume <session_id>` | `thread/resume` | `session/resume` |
| 도구 승인 | TUI 대화상자 | TUI 대화상자 | TUI 대화상자 |

- 제공자별 **격리 프로필**: `~/.haskell-agent/<provider>`(권한 0700)를 쓰므로 기존 CLI 프로필을 건드리지 않는다. 단, Antigravity 토큰은 `agy`가 OS 키링에 저장하므로 터미널의 `agy` 로그인과 공유된다.
- 어시스턴트 답변의 **Markdown 구문 강조**: 제목, 코드 블록·인라인 코드, 굵게·기울임, 목록 기호, 인용, 링크·URL, 구분선에 색을 입힌다. 기호(`**`, `` ` `` 등)는 지우지 않고 흐리게 표시하므로 복사한 텍스트는 원문과 같다. 모호한 표기(`2 * 3`, `snake_case`, 닫히지 않은 기호)는 강조하지 않고, 4 KiB를 넘는 한 줄은 기본색(코드 블록 안이면 코드 색) 한 가지로 그린다.
- **Org-mode 답변**: `/format org`로 바꾸면 런타임에 Org 문법으로 답하라는 지시를 붙이고, 답변을 Org 규칙(제목 `*`, `#+begin_src` 블록, `*굵게*` `/기울임/` `_밑줄_` `+취소선+` `=verbatim=` `~code~`, `[[대상][설명]]` 링크, `#+키워드`, `TODO`/`DONE`)으로 강조한다. 이미 받은 답변은 받을 때의 형식 그대로 둔다.
- 제공자별 **질문 이력**: 에이전트에 보낸 질문을 `~/.haskell-agent/<provider>/history.jsonl`에 남기고, 다음 실행 때 ↑/↓로 다시 불러온다(아래 [질문 이력](#질문-이력) 참고).
- 제공자별 **시스템 프롬프트**: `~/.haskell-agent/<provider>/system-prompt.md`가 있으면 매 턴 읽어 런타임에 넘긴다(아래 [시스템 프롬프트](#시스템-프롬프트) 참고).
- **명령 실행 Pane과 셸**: `!명령`으로 작업 디렉터리에서 명령을 실행하면 출력이 별도 Pane에 흘러나온다(화면 폭이 100칸 이상이면 오른쪽, 좁으면 아래). 실패한 명령의 출력 끝부분은 다음 메시지와 함께 에이전트에게 전달된다. 에이전트가 실행한 셸 명령과 그 출력도 같은 Pane에 쌓인다(Claude · Codex · Antigravity). `/shell`은 화면을 잠시 내려놓고 내 셸을 작업 디렉터리에서 연다(아래 [명령 실행과 셸](#명령-실행과-셸) 참고).
- 시작하면 세 제공자의 로그인 상태를 동시에 확인한다. 프로필 디렉터리는 이때 처음 만들어지며, 여러 제공자가 같은 루트를 동시에 만들어도 안전하다.
- 자식 프로세스 환경에서 API 키 계열 변수(`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY` 등)를 제거해 구독 계정 경로만 쓴다.
- 모든 작업은 제한 시간 300초 안에서 실행되고, 취소·시간 초과·종료 시 런타임의 프로세스 그룹 전체를 정리한다.

## 요구 사항

- [GHCup](https://www.haskell.org/ghcup/)으로 설치한 GHC 9.10.3과 cabal 3.16.1.0 이상
- 포맷·린트용 `fourmolu`, `hlint` (스크립트와 `make format` · `make lint`가 쓴다)
- 형식 검증용 SMT 솔버 `z3` (스크립트와 `make verify`가 쓴다. LiquidHaskell 자체는 cabal이 빌드한다)
- 쓰려는 제공자의 공식 CLI가 `PATH`에 있어야 한다: `claude`, `codex`, `agy`
- 대화형 터미널(TTY). macOS와 Linux를 지원한다(`unix` 패키지에 의존하므로 Windows는 지원하지 않는다).

## 설치 방법

```bash
make install
```

`cabal update`와 `cabal build all --only-dependencies --enable-tests --enable-benchmarks`를 실행해 의존성을 빌드한다. 버전은 `cabal.project.freeze`에 고정돼 있다.

의존성 설치부터 포맷·린트·빌드·LiquidHaskell 검증·테스트·실행까지 한 번에 하려면 스크립트를 쓴다. PowerShell 7 이상에서는 같은 일을 하는 `scripts/run.ps1`을 쓴다(옵션은 `-InstallTools` · `-SkipInstall` · `-SkipVerify` · `-SkipRun`).

```bash
scripts/run.sh
```

| 옵션 | 동작 |
| --- | --- |
| `--install-tools` | 없는 도구를 먼저 설치한다: GHC · cabal(ghcup), `fourmolu` · `hlint`(cabal), `z3`(시스템 패키지 관리자, sudo를 물을 수 있다) |
| `--skip-install` | 패키지 색인 갱신과 의존성 빌드를 건너뛴다 |
| `--skip-verify` | LiquidHaskell 검증을 건너뛴다 |
| `--skip-run` | 테스트까지만 하고 TUI를 열지 않는다 |

스크립트는 활성 GHC가 `HASKELL_AGENT_GHC`(기본 9.10.3)와 다르거나 `fourmolu` · `hlint` · `z3`가 없으면 중단한다. 의존성은 테스트와 벤치마크용까지 빌드하고, 대화형 터미널이 아니면 TUI 실행 단계를 건너뛴다. Windows에서 `run.ps1`은 `unix` 패키지가 필요 없는 패키지만 빌드·검증·테스트하고 TUI는 열지 않는다(`-Portable`로 다른 OS에서도 같은 범위로 돌릴 수 있다).

### 형식 검증 (LiquidHaskell)

순수 도메인 패키지(`kernel` · `identity` · `chat` · `reasoning`)의 `{-@ ... @-}` 정제 타입 명세를 LiquidHaskell로 검증한다. 각 패키지의 cabal 플래그 `liquid`(기본 꺼짐)가 플러그인을 켜고, `cabal.project.liquid`가 이 플래그를 켠 별도 구성을 `dist-newstyle/liquid`에 빌드하므로 일반 빌드와 릴리스 바이너리는 LiquidHaskell과 z3에 의존하지 않는다. 버전은 `cabal.project.liquid.freeze`에 고정돼 있다.

```bash
make verify
```

지금 증명하는 성질: 수리 시도 횟수는 1 이상이고 한도(1–5)를 넘지 않는다(`Reasoning.Repair`), 로그인과 턴 상태 기계의 종료 상태는 어떤 신호에도 바뀌지 않는다(`Identity.SignIn` · `Chat.Turn`), 검증을 통과한 질문 목록은 1–16개다(`Chat.Interaction`), UTF-8 폭은 1–4바이트다(`Reasoning.Policy`). GHC가 이미 패턴 완전성을 검사하므로 LiquidHaskell의 전역성 검사가 오탐을 내는 모듈은 `--no-totality`로, 종료성을 증명하지 못한 `Reasoning.ProjectCheck.plain`은 `lazy`로 표시했다.

## 실행 방법

```bash
make run
```

`haskell-agent [DIRECTORY]`로 실행한다. 표준 입출력이 TTY가 아니면 종료 코드 1로 끝난다. 실행하면 대체 화면에 전체 화면 TUI가 열린다.

에이전트가 코드를 읽고 쓰는 **작업 디렉터리**는 다음 순서로 정한다.

1. 명령줄 인자 `DIRECTORY` (`haskell-agent ~/projects/demo`)
2. 환경 변수 `HASKELL_AGENT_WORKDIR`
3. 실행한 현재 디렉터리

- 상대 경로는 실행한 디렉터리 기준이고 `~`는 홈 디렉터리다. 없는 디렉터리이거나 인자가 둘 이상이면 종료 코드 2로 끝난다. 디렉터리를 만들어 주지는 않는다.
- 실행 중에는 `/cd DIRECTORY`로 바꾼다(상대 경로는 지금의 작업 디렉터리 기준). 런타임의 세션은 디렉터리에 묶여 있으므로 바꾸면 새 세션이 시작된다. `/cd`만 치면 지금의 작업 디렉터리를 보여 준다.
- 지금의 작업 디렉터리는 화면 맨 위 헤더 끝에 항상 보인다(길면 앞부분을 `…`로 줄인다). `/cd pro`까지 치고 Tab을 누르면 디렉터리 이름이 완성된다. `.`으로 시작하는 숨은 디렉터리는 `.`을 쳤을 때만 후보에 나온다.
- 런타임 프로세스, `/check` 명령, `/property` 테스트가 모두 이 디렉터리에서 실행되고, 질문 이력의 `cwd`에도 이 값이 남는다.
- 작업 디렉터리는 시작 위치일 뿐 울타리가 아니다. 그 밖의 파일을 건드릴 수 있는지는 각 런타임의 권한 설정(`/permission`, `/sandbox`, `/mode`)이 정한다.

### Make 타깃

| 타깃 | 동작 |
| --- | --- |
| `make all` | `clean` → `format` → `lint` → `build` → `verify` → `test` |
| `make install` | 패키지 색인 갱신과 의존성 빌드 |
| `make build` | `cabal build all --enable-tests --enable-benchmarks` |
| `make verify` | LiquidHaskell로 도메인 패키지의 정제 타입 검증 |
| `make test` | `cabal test all --test-show-details=direct` |
| `make run` | TUI 실행 |
| `make format` | `fourmolu --mode inplace` |
| `make lint` | `hlint` |
| `make doc` | haddock 문서 생성 |
| `make coverage` | HPC 커버리지와 함께 테스트 |
| `make bench` | 줄바꿈 캐시·JSON 디코딩 등 성능 측정 |
| `make repl` | `cabal repl exe:haskell-agent` |
| `make clean` | 빌드 산출물 삭제 |

### 릴리스 패키지

```bash
scripts/release.sh
```

`-O2`로 릴리스 바이너리를 빌드해 `dist/`에 `.tar.gz` 번들과 `SHA256SUMS`, 그리고 설치 파일을 만든다. `--target`으로 종류를 고른다: `auto`(기본), `macos`(.pkg), `deb`, `rpm`, `linux`(.deb + .rpm), `none`(번들만). `--version`으로 버전을 지정하고, 생략하면 `packages/main/haskell-agent.cabal`의 버전을 쓴다. `--skip-verify`는 LiquidHaskell 검증을 건너뛴다.

## 사용법

일반 텍스트를 입력하고 Enter를 누르면 현재 제공자에게 메시지를 보낸다. `/`로 시작하는 줄은 명령이다.

| 묶음 | 명령 | 동작 |
| --- | --- | --- |
| Account | `/login` | 브라우저로 로그인 |
| | `/login device` | 디바이스 코드로 로그인 (Codex 전용) |
| | `/logout`, `/status` | 로그아웃, 로그인 상태 확인 |
| Provider and session | `/provider claude\|codex\|antigravity` | 제공자 전환 (새 세션 시작). `chatgpt`는 `codex`, `agy`는 `antigravity`의 별칭이다 |
| | `/new`, `/resume ID` | 새 세션, 이전 세션 이어가기 |
| | `/cd [DIRECTORY]` | 작업 디렉터리 변경 (새 세션 시작). 경로가 없으면 지금의 작업 디렉터리 표시 |
| | `/format markdown\|org` | 답변 문법과 구문 강조 방식 (새 세션 시작, 기본 `markdown`) |
| Model | `/models`, `/model [ID]` | 모델 목록, 모델 지정 (ID가 없으면 기본 모델) |
| Permissions | `/permission default\|acceptEdits\|plan\|auto\|dontAsk\|bypassPermissions` | Claude 전용: 도구 사용 승인 방식 |
| | `/approval untrusted\|on-request\|never` | Codex 전용: 명령 실행 전 승인 시점 (기본 `untrusted`) |
| | `/sandbox read-only\|workspace-write\|danger-full-access` | Codex 전용: 명령이 건드릴 수 있는 범위 (기본 `read-only`) |
| | `/mode default\|accept-edits\|auto\|plan` | Antigravity 전용: 묻지 않고 승인할 범위 (기본 `default`). `default`는 편집과 명령 전에 묻고, `accept-edits`는 작업 공간의 파일 편집을 묻지 않고, `auto`는 편집과 안전한 명령을 승인하고 되돌릴 수 없는 일만 묻고, `plan`은 실행 전에 계획부터 세운다 |
| Verification | `/verify ask\|on\|off` | 답변에 든 Lean 주장의 자동 검사. 기본은 `on`, `ask`는 블록이 없으면 되묻는다 |
| Verification | `/prove CLAIM` | 주장을 Lean 명제로 옮기고, 명제를 확인받은 뒤, 증명을 Lean으로 검사 (`lean` 필요) |
| | `/proof` | 마지막으로 검증된 명제와 증명 보기 |
| | `/runner [확장자 명령\|off]` | `/property`가 테스트를 실행하는 방법(예: `/runner py python3`) |
| | `/property 주장` | 에이전트가 실제 코드에 대한 속성 테스트를 쓰고, 확인받은 뒤, 하네스가 실행해 반례를 찾는다 |
| | `/check [명령\|off]` | 프로젝트 검사 명령 설정(예: `/check cabal test all`). 명령 없이 쓰면 지금 실행, `off`는 해제 |
| | `/repair [N\|off]` | 검사가 실패하면 에이전트에게 고치게 하고 다시 검사하기를 최대 N번(1~5) 되풀이한다. 기본은 꺼짐, 인자 없이 쓰면 현재 설정 |
| Terminal | `!명령` | 작업 디렉터리에서 명령을 `/bin/sh -c`로 실행하고 출력을 Pane에 보인다 |
| | `/shell` | 화면을 내려놓고 `$SHELL`을 작업 디렉터리에서 연다. `exit`하면 돌아온다 |
| | `/pane [auto\|off]` | 출력 Pane 숨기기 · 다시 보이기. `auto`(기본)는 명령이 실행되면 Pane을 열고, `off`는 직접 열 때까지 닫아 둔다 |
| General | `/help`, `/quit` (`/exit`) | 도움말, 종료 |

키는 Emacs를 따른다. `C-`는 Ctrl, `M-`는 Alt이고, Alt가 전달되지 않는 터미널에서는 Esc를 누른 뒤 그 키를 누르면 된다(`ESC v` = `M-v`). `C-x`나 `ESC`를 누르면 상태 줄에 `C-x-` · `ESC-`가 나와 다음 키를 기다린다는 것을 알려 준다. 글자 키를 누르면 어느 영역을 읽고 있었든 입력 줄로 돌아가 그 글자가 입력된다. 검색(`C-s`)은 아직 없다.

| 키 | 동작 |
| --- | --- |
| Enter | 전송. 대화 기록이나 Pane을 읽는 중이면 입력 줄로 돌아간다 |
| C-x o | 포커스를 입력 줄 → 대화 기록 → 출력 Pane → 입력 줄 순으로 옮긴다 (Pane이 없으면 둘 사이). 포커스가 있는 영역은 상태 줄에 `[Conversation]` · `[Pane]`으로, Pane 제목 줄은 청록색으로 표시된다 |
| C-x 1, C-x 0 | 출력 Pane 닫기 (`/pane`으로 다시 연다) |
| C-x C-c | 종료 |
| C-g | 대화상자가 있으면 거절 → 작업 중이면 취소 → 아니면 입력 줄로 돌아가기. 누르다 만 `C-x` · `ESC`도 취소한다 |
| C-v / M-v | 포커스가 있는 영역을 한 쪽 아래 / 위로. 입력 줄에 있을 때는 대화 기록이 대상이다 |
| M-< / M-> | 포커스가 있는 영역의 맨 처음 / 맨 끝 |
| C-n / C-p, ↓ / ↑ | 읽는 중에는 한 줄 아래 / 위, 입력 줄에서는 이전 입력 불러오기 (지난 실행에서 보낸 질문 포함) |
| C-M-v | 다른 영역을 한 쪽 아래로 (입력 줄 · 대화 기록에서는 Pane, Pane에서는 대화 기록) |
| C-l | 대화 기록과 Pane을 모두 맨 끝으로 |
| Ctrl-C | 대화상자가 있으면 거절 → 작업 중이면 취소 → 입력이 있으면 지우기 → 아니면 종료 |
| Ctrl-D | 입력이 비어 있고 작업 중이 아니면 종료, 입력이 있으면 커서 위치의 글자 삭제 |
| PgUp / PgDn | 포커스가 있는 영역 스크롤 (대화 기록은 반 화면씩) |
| 마우스 휠 | 포인터 아래 영역을 스크롤한다. 대화 기록 위에서는 대화 기록, 출력 Pane 위에서는 Pane (한 칸에 3줄) |
| Home / End | 입력 줄이 비어 있거나 읽는 중일 때 맨 처음 / 맨 끝으로. End는 대화 기록과 Pane을 모두 맨 끝으로 되돌린다. 입력 중에는 줄 편집 |
| Alt-PgUp / Alt-PgDn, Alt-↑ / Alt-↓ | 포커스를 옮기지 않고 다른 영역 스크롤 (↑/↓는 한 줄씩). Shift-PgUp/PgDn도 받지만 많은 터미널이 자체 스크롤에 써서 앱에 전달하지 않는다 |
| Tab | `/cd ` 뒤의 디렉터리 이름 완성. 후보가 하나면 채우고, 여럿이면 공통 부분까지 채운 뒤 후보를 보여 준다. 그 밖의 입력에서는 공백 한 칸 |
| C-a / C-e, C-b / C-f, M-b / M-f | 입력 줄에서 줄 처음 / 끝, 한 글자, 한 단어 이동 (← / → / Home / End, Alt-← / Alt-→도 된다) |
| C-d, M-d, M-DEL, C-k, C-u, C-w | 글자 삭제, 뒤 단어 · 앞 단어 지우기, 줄 끝까지 · 줄 처음까지 지우기, 공백 단위로 앞 단어 지우기 (C-u · C-w는 readline 방식) |
| C-y, C-t | 마지막으로 지운 텍스트 붙이기, 앞뒤 글자 바꾸기 |

스크롤해서 지난 내용을 보고 있으면 상태 줄에 `↑ N lines up`이 나오고(작업 중에도), Pane은 제목 줄에 `N lines up`이 나온다. 그동안 새 내용이 와도 보던 자리가 유지된다. 메시지를 보내면 대화 기록은 맨 끝으로 돌아간다.

마우스 휠을 받으려고 마우스 보고 모드를 켜므로, 텍스트를 선택해 복사할 때는 수정 키를 누른 채 드래그한다(iTerm2 · Terminal.app은 Option, 그 밖의 터미널은 대개 Shift).

도구 승인 대화상자에서는 `y`로 허용, `n` · Enter · Esc로 거절한다. 대화상자가 뜬 직후 0.5초 동안은 미리 친 키를 받지 않는다. 요청 내용이 화면보다 길면 PgUp/PgDn이나 마우스 휠로 넘겨 보며, 끝까지 본 뒤에만 허용할 수 있다. 방향 제어·폭 0 문자는 `<U+202E>`처럼 표기된다. 에이전트가 질문을 하면 선택지 번호나 직접 쓴 답을 입력하고 Enter로 보내며, Esc로 취소한다. 붙여넣은 텍스트는 승인 대화상자에 영향을 주지 않고, 줄바꿈과 탭은 공백으로 바뀐다.

## 명령 실행과 셸

- `!cabal build all`처럼 `!` 뒤에 명령을 쓰면 작업 디렉터리에서 `/bin/sh -c`로 실행한다. 표준 출력과 표준 오류가 줄 단위로 Pane에 나타난다. Pane은 실행 기록이다. 실행마다 `! 명령 · 상태`(내가 실행) 또는 `● 명령 · 상태`(에이전트가 실행) 머리줄이 붙고 그 아래에 출력이 이어진다. 상태는 `running` · `exit N` · `cancelled` · `timed out`(내 명령), `running` · `exit N` · `done` · `failed`(에이전트의 명령)이다.
- 화면 폭이 100칸 이상이면 Pane이 오른쪽(폭의 2/5)에, 그보다 좁으면 대화 기록 아래(높이의 약 1/3)에 놓인다. `/pane`으로 숨기거나 다시 보이고, `C-x o`로 포커스를 옮겨 Emacs 키로 스크롤한다. 뒤로 스크롤해 둔 동안에는 새 출력이 와도 보던 자리가 유지된다.
- 실행 중에는 다른 작업처럼 Ctrl-C로 취소한다. 제한 시간은 1800초이고, 취소·시간 초과 시 프로세스 그룹 전체를 정리한다. 명령의 표준 입력은 닫혀 있으므로 입력을 기다리는 프로그램은 `/shell`에서 실행한다.
- 색은 세 가지로 입힌다.
  - **프로그램이 낸 색**: 출력에 든 색 지정(SGR: 기본 16색, 256색, 24비트 색, 굵게 · 흐리게 · 기울임 · 밑줄 · 반전)을 그대로 보인다. `!명령`에는 `FORCE_COLOR=1`과 `CLICOLOR_FORCE=1`을 넘겨 색을 켜 달라고 한다. 출력이 터미널이 아닌 파이프라서 이 변수를 따르지 않는 프로그램(`git`, `ls`, `grep` 등)은 색이 없다. `NO_COLOR`가 설정돼 있으면 넘기지 않는다.
  - **명령줄**: 머리줄의 명령에서 프로그램 이름(굵게), 옵션(노랑), 따옴표 문자열(초록), 변수와 `이름=값`(청록), `|` · `;` · `&&` · `>` 같은 연산자(자홍)를 구분하고, 상태는 성공이면 초록, 실패면 빨강, 실행 중 · 중단이면 노랑이다.
  - **색이 없는 출력**: 프로그램이 색을 내지 않은 줄에만 가벼운 규칙을 적용한다. `error:` · `fatal:` · `FAILED` 등이 든 줄은 빨강, `warning:` · `WARN`은 노랑, 줄 앞의 `파일:줄:열:` 위치는 굵게, `@@ ` 줄이 한 번 나온 뒤의 `+` · `-` 줄은 초록 · 빨강이다. 추측이므로 틀릴 수 있다.
- 커서 이동 같은 그 밖의 터미널 제어 문자열은 지운다. `\r`로 덮어쓰는 진행 표시는 마지막 내용만 남는다. 출력은 실행마다 최근 2000줄, 실행은 최근 50개까지 보관한다.
- 명령이 0이 아닌 상태로 끝나면 출력 끝부분(글자가 있는 마지막 20줄)을 다음 메시지와 함께 에이전트에게 넘긴다. 그래서 `!cabal test all`이 실패한 뒤 "고쳐 줘"라고만 써도 된다. 성공하거나 취소한 명령의 출력은 넘기지 않는다.
- 에이전트가 실행한 셸 명령도 Pane에 기록된다. 런타임이 명령을 직접 실행하고 알려 주는 만큼만 보이므로 제공자마다 다르다.

  | 제공자 | 출력이 나타나는 때 | 끝난 뒤 상태 |
  | --- | --- | --- |
  | Claude (`Bash` 도구) | 명령이 끝났을 때 한꺼번에 | `done` · `failed` |
  | Codex (`commandExecution`) | 실행 중에 조각 단위로 | `exit N` |
  | Antigravity (`execute` 도구) | 명령이 끝났을 때 한꺼번에 | `exit N` |

  에이전트가 명령을 실행하면 Pane이 저절로 열린다. `/pane`으로 닫아도 다음 명령에 다시 열리므로, 계속 닫아 두려면 `/pane off`를 쓴다(기록은 계속되고 `/pane`으로 볼 수 있다). `/pane auto`로 되돌린다. Read · Edit 같은 다른 도구의 결과는 넣지 않는다.
- `/shell`은 TUI를 잠시 끄고 `$SHELL`(없으면 `/bin/sh`)을 작업 디렉터리에서 연다. 에디터나 `git`처럼 터미널 전체가 필요한 일을 하고 `exit`하면 화면이 그대로 돌아온다. 셸에서 한 일은 에이전트에게 전달되지 않는다.
- `!명령`과 `/shell`은 에이전트 런타임과 달리 실행한 환경 변수를 그대로 물려받고, 런타임의 권한 정책과 무관하게 내 권한으로 실행된다.

## 주장 검증 (`/prove`)

`/prove 주장`은 에이전트의 답을 Lean 4로 검사한다. 에이전트가 주장을 Lean 명제로 옮기면 그 명제가 주장과 같은 뜻인지 사용자에게 묻고, 승인하면 에이전트가 쓴 증명을 Lean이 검사한다. 거부된 증명은 Lean의 진단과 함께 에이전트에게 돌려보내 최대 3번 시도한다. `✔ Verified`는 Lean이 증명을 받아들였고 허용한 공리(`propext`, `Classical.choice`, `Quot.sound`)만 썼다는 뜻이다. 명제가 거짓이면 에이전트는 부정 명제를 증명할 수 있고, Lean이 그것을 받아들이면 `✘ Refuted`로 표시한다. 어느 쪽도 증명하지 못하면 `✘ Unverified`다.

- Lean은 증명이 **명제**에 맞는지만 확인한다. 명제가 주장과 같은 뜻인지는 승인 대화상자에서 직접 판단해야 한다.
- 기본은 코어 Lean이다(자연수·명제 논리 수준). `HASKELL_AGENT_LEAN_PROJECT`에 **이미 빌드한** Lake 프로젝트를 지정하면 그 프로젝트의 라이브러리(기본 `Mathlib`)를 가져와 실수·대수 등의 주장도 검사한다. 프로젝트를 빌드하지는 않으므로 먼저 `lake exe cache get`이나 `lake build`를 해 두어야 한다. 첫 검사는 Mathlib을 읽느라 20초쯤 걸릴 수 있고 이후는 검사당 3초쯤이다.
- Lean은 `bwrap`으로 격리해 실행한다(네트워크 없음, 홈 디렉터리 숨김). `bwrap`이 없거나 격리를 시작하지 못하면 **실행을 거부**한다. 격리 없이 쓰려면 `HASKELL_AGENT_SANDBOX=off`로 실행하고, 그때는 그 사실을 알린다.
- 프로젝트 검사(`/check`)와 속성 테스트(`/property`)도 같은 방식으로 격리한다. 네트워크가 없고, 작업 디렉터리에 쓴 것만 남는다. 홈 디렉터리는 쓸 수 있는 것처럼 보이지만 쓴 내용은 명령이 끝나면 버려진다(빌드 도구가 캐시·로그를 쓸 수 있게 하기 위해서다). `/tmp`와 `/run`은 비어 있다. 환경 변수는 런타임과 같은 허용 목록만 넘기므로 `JAVA_HOME`, `GOPATH`, `VIRTUAL_ENV` 같은 변수가 필요하면 `HASKELL_AGENT_PASS_ENV`에 적는다. 네트워크가 필요한 검사는 `HASKELL_AGENT_SANDBOX=off`로만 돌릴 수 있다. `!명령`과 `/shell`은 사용자가 직접 실행하는 것이라 격리하지 않는다.
- 실제 Claude · Codex · Antigravity 계정으로 코어 Lean과 Mathlib 양쪽에서 확인했다. `/prove`가 도는 동안 에이전트가 도구나 명령을 쓰겠다고 하면 묻지 않고 거절한다. 사용자에게 묻는 것은 명제 승인 하나다.

코드에 대한 주장도 `/prove`로 다룰 수 있다(예: `/prove the Haskell function rev [] = [] ; rev (x:xs) = rev xs ++ [x] satisfies rev (rev xs) = xs`). 에이전트가 코드를 Lean 정의로 옮기고, 승인 대화상자가 정의와 명제를 함께 보여 준다. 이때 Lean이 보증하는 것은 **승인한 Lean 정의**의 성질이지 원래 코드의 성질이 아니다. 정의가 원래 코드와 같은지는 승인할 때 직접 확인해야 하고, 결과 줄에도 그 사실이 표시된다. 순수 함수의 성질에만 맞다.

일반 대화에서도 검사한다. 답이 Lean으로 쓸 수 있는 수학적 명제에 기대면 에이전트가 답 끝에 `claim` 블록(명제와 증명)을 붙이고, 하네스가 그것을 Lean으로 검사해 답 아래에 `✔ Lean-checked` 또는 `✘ Not checked`를 보인다. 기본 모드(`/verify on`)는 답에 든 블록만 검사한다. `/verify ask`로 바꾸면 블록이 없는 답에 한 번 되물어 받은 블록을 검사한다. 아예 끄려면 `/verify off`.

- `Lean-checked`는 `Verified`보다 약하다. 명제를 고른 것이 에이전트이고 사용자가 확인하지 않았다. 화면에 보이는 그 명제가 참이라는 것만 뜻한다.
- 기본 모드에서는 에이전트가 블록을 붙이지 않으면 아무것도 검사하지 않는다(예: Codex는 "두 문장으로 답하라" 같은 제약이 있으면 생략했다). 표시가 없다는 것은 "틀렸다"가 아니라 검사하지 않았다는 뜻이다.
- `ask` 모드는 블록 없는 답마다 턴을 하나 더 쓴다. 수학과 무관한 대화에서는 턴 수가 두 배가 된다.

자세한 설계는 [docs/design.md](docs/design.md) 14절에 있다.

## 시스템 프롬프트

각 런타임은 자체 기본 시스템 프롬프트를 쓴다. 제공자 프로필 디렉터리에 `system-prompt.md`를 두면 그 내용을 덧붙인다. 파일은 매 턴 시작 시 읽으므로 고친 내용은 재시작 없이 다음 턴부터 적용된다.

```
~/.haskell-agent/claude/system-prompt.md
~/.haskell-agent/codex/system-prompt.md
~/.haskell-agent/antigravity/system-prompt.md
```

| 제공자 | 전달 방식 | 세션 재개 시 |
| --- | --- | --- |
| Claude | `claude -p --append-system-prompt=<내용>` (기본 프롬프트 뒤에 추가) | Claude가 대화 첫 요청의 시스템 프롬프트를 기록해 재사용하므로, 파일을 고쳐도 새 대화부터 반영된다 |
| Codex | `thread/start` · `thread/resume`의 `developerInstructions` | 재개할 때도 현재 파일 내용을 다시 보낸다 |
| Antigravity | ACP에 해당 필드가 없어 새 세션의 첫 메시지 앞에 `<system-instructions>…</system-instructions>`로 붙인다 | 이미 대화 기록에 있으므로 다시 붙이지 않는다 |

- 파일이 없거나 공백뿐이면 런타임 기본값을 그대로 쓴다. 앞뒤 공백은 잘라낸다.
- UTF-8이어야 하고 최대 64 KiB이며 NUL 문자를 쓸 수 없다. 조건에 맞지 않으면 런타임을 띄우기 전에 오류로 턴을 멈춘다.
- `HASKELL_AGENT_HOME`을 바꾸면 그 루트 아래의 `<provider>/system-prompt.md`를 읽는다.

## 질문 이력

에이전트에 보낸 질문은 전송 직후 제공자 프로필의 `history.jsonl`(권한 0600)에 한 줄씩 덧붙는다. 응답을 기다리다 취소하거나 앱이 죽어도 질문은 남는다. 슬래시 명령과 에이전트의 답변은 저장하지 않는다.

```
~/.haskell-agent/claude/history.jsonl
~/.haskell-agent/codex/history.jsonl
~/.haskell-agent/antigravity/history.jsonl
```

```json
{"time":"2026-12-02T10:15:30Z","session":"0199a213-…","cwd":"/Users/me/project","text":"질문 내용"}
```

- `time`은 UTC, `session`은 보낼 때의 세션 ID(새 세션의 첫 질문은 `null`), `cwd`는 보낼 때의 작업 디렉터리다.
- 시작할 때와 `/provider`로 바꿀 때 그 제공자의 최근 1000개를 읽어 ↑/↓ 이력으로 쓴다. 연달아 같은 질문은 하나로 합치고, 파일 끝 4 MiB만 읽는다.
- 일반 텍스트 파일이므로 직접 읽거나 고쳐도 된다. 해석할 수 없는 줄은 건너뛴다. 파일은 자동으로 줄어들지 않으니 필요하면 직접 정리한다.
  ```bash
  jq -r '.text' ~/.haskell-agent/claude/history.jsonl | tail -20
  ```
- 질문에 붙여넣은 비밀번호나 토큰도 평문으로 남는다. `HASKELL_AGENT_HISTORY=off`로 실행하면 이력을 읽지도 쓰지도 않는다.

## 프로젝트 검사 (`/check`)

에이전트가 코드를 고친 뒤 "테스트가 통과한다"고 말해도 그것은 모델의 말이다. `/check 명령`으로 검사 명령을 정해 두면, 에이전트가 파일을 바꿨을 수 있는 턴이 끝날 때마다 하네스가 그 명령을 직접 실행하고 종료 상태로 판정을 보인다.

```
/check cabal test all
```

- `✔ Check passed`는 명령이 종료 상태 0으로 끝났다는 뜻이고, `✘ Check failed`는 그 밖의 종료 상태다(출력의 끝 20줄을 함께 보인다). 제한 시간(기본 600초)을 넘기면 `✘ Check did not finish`다.
- 자동 실행의 기준은 도구가 파일에 미치는 영향이다. 파일을 고치는 도구(Claude의 `Edit`·`Write`, Codex의 `fileChange`, Antigravity의 `edit`·`delete`·`move`)나 영향을 알 수 없는 도구(셸 명령, MCP 도구 등)가 완료된 턴 뒤에만 돈다. 읽기·검색만 한 턴 뒤에는 돌지 않는다. 고친 파일을 런타임이 알려 주면 도구 줄(`• Edit completed · calc.py`)과 검사 직전의 `Files changed in this turn: …` 안내에 보인다.
- 실패한 검사의 출력은 다음에 보내는 메시지 하나에 붙어 에이전트에게 전달된다. 그래서 "고쳐줘"라고만 써도 에이전트가 무엇이 실패했는지 안다. 출력에 `파일:줄[:열]`이나 Python의 `File "…", line N` 꼴이 있으면 그 위치를 최대 12개 뽑아 함께 보낸다(화면에 보이는 끝 20줄 밖에 있던 것도 포함한다).
- 명령은 셸 없이 실행한다. 첫 낱말이 프로그램이고 나머지가 인자다. `&&`나 파이프가 필요하면 스크립트 파일로 만들어 그 경로를 준다.
- 명령은 **격리 없이 사용자 권한으로** 작업 디렉터리에서 실행된다. 검사를 켜면 에이전트가 고친 코드가 확인 없이 테스트로 실행되므로, 신뢰하지 않는 저장소에서는 켜지 않는다.
- "통과"는 테스트가 다루는 경우에 대해서만 말한다. 에이전트가 테스트를 약하게 고쳐도 통과로 뜬다.
- 명령은 실행하는 동안만 유지된다.

### 자동 수리 (`/repair`)

```
/check cabal test all
/repair 3
```

`/repair N`을 켜 두면 검사가 실패했을 때(자동 실행이든 `/check`로 직접 돌렸든) 하네스가 실패 보고를 붙인 수리 요청을 에이전트에게 보내고, 그 턴이 끝나면 검사를 다시 돌린다. 통과하거나 N번을 다 쓸 때까지 되풀이한다.

- `✔ Repaired · the check passes after 2 repair attempts by Claude`는 수리 턴 뒤에 하네스가 돌린 검사가 통과했다는 뜻이다. 에이전트의 말이 아니라 검사의 종료 상태다.
- `✘ Not repaired`는 두 경우다. 횟수를 다 쓰고도 실패했거나(이때 마지막 실패 보고는 다음에 보내는 메시지에 붙는다), 수리 턴이 파일을 하나도 바꾸지 않았다(같은 검사를 다시 돌려도 결과가 같으므로 멈춘다).
- 수리 턴은 보통 턴이다. 도구 요청은 평소의 승인 정책대로 사용자에게 묻고, Ctrl-C로 언제든 멈출 수 있다. 취소, 턴 실패, 검사 시간 초과, `/repair off`, `/check off`는 수리를 끝낸다.
- 수리 요청문은 화면에 안내 한 줄(`Repair attempt 1/3: …`)로만 보이고 질문 이력에는 남지 않는다. 요청문은 테스트를 약하게 고치거나 지우지 말라고 하지만 **하네스가 그것을 강제하지는 못한다.** 무엇이 바뀌었는지는 `Files changed in this turn` 안내와 저장소의 diff로 확인해야 한다.
- 기본은 꺼짐이다. 켜면 사용자가 시키지 않은 턴이 최대 N번 돌고 그만큼 사용량이 든다. 설정은 실행하는 동안만 유지된다.

## 반례 탐색 (`/property`)

`/prove`가 코드를 Lean 정의로 옮겨 증명한다면, `/property`는 **실제 코드를 직접 호출해** 주장을 깨는 입력을 찾는다.

```
/runner py python3
/property calc.py의 mean(values)는 어떤 정수 리스트를 주어도 예외를 일으키지 않는다
```

에이전트가 속성 테스트 프로그램을 쓰면 승인 대화상자가 그 전문을 보여 준다. 승인하면 하네스가 `haskell-agent-property.<확장자>`로 저장해 실행하고 지운다.

- `✘ Counterexample`은 테스트가 주장을 깨는 입력을 찾았다는 뜻이고 그 입력이 함께 표시된다. 다음 메시지에 붙어 에이전트에게 전달된다.
- `✔ No counterexample found`는 **증명이 아니다.** 승인한 그 테스트가 반례를 못 찾았다는 뜻일 뿐이다. 테스트를 쓴 것이 에이전트이므로, 승인할 때 테스트가 주장을 제대로 검사하는지 읽어야 한다.
- `✘ Not tested`는 테스트가 깨졌거나(가져오기 오류 등) 끝나지 않았다는 뜻이다.
- 프로그램은 **격리 없이 사용자 권한으로** 실행된다. 승인은 "실행해도 안전한가"에 대한 답이기도 하다. 화면보다 길면 끝까지 넘겨 본 뒤에만 승인할 수 있다.
- 같은 이름의 파일이 이미 있으면 덮어쓰지 않고 거절한다.

자세한 설계는 [docs/design.md](docs/design.md) 15절에 있다.

## 환경 변수

| 변수 | 기본값 | 용도 |
| --- | --- | --- |
| `HASKELL_AGENT_HOME` | `~/.haskell-agent` | 프로필 루트 (제공자별 `claude` / `codex` / `antigravity` 하위 디렉터리) |
| `HASKELL_AGENT_WORKDIR` | (실행한 디렉터리) | 에이전트의 작업 디렉터리. 명령줄 인자가 있으면 인자가 우선한다 |
| `HASKELL_AGENT_CLAUDE_EXECUTABLE` | `claude` | Claude 런타임 실행 파일 |
| `HASKELL_AGENT_CODEX_EXECUTABLE` | `codex` | Codex 런타임 실행 파일 |
| `HASKELL_AGENT_ANTIGRAVITY_EXECUTABLE` | `agy` | Antigravity 런타임 실행 파일 |
| `HASKELL_AGENT_PASS_ENV` | (없음) | 런타임과 프로젝트 검사에 추가로 넘길 환경 변수 이름(쉼표로 구분). 기본으로는 `PATH`·`HOME`·로캘·프록시 등 허용 목록만 넘긴다. `SSH_AUTH_SOCK`은 기본으로 넘기지 않으므로 에이전트가 SSH 키를 써야 하면 여기에 적는다 |
| `HASKELL_AGENT_SANDBOX` | (켜짐) | `off`이면 Lean, 프로젝트 검사, 속성 테스트를 격리 없이 사용자 권한으로 실행한다. 켜져 있는데 `bwrap`을 쓸 수 없으면 실행을 거부한다 |
| `HASKELL_AGENT_HISTORY` | (켜짐) | `off`이면 질문 이력을 읽지도 쓰지도 않는다 |
| `HASKELL_AGENT_LEAN_EXECUTABLE` | `lean` | `/prove`가 쓰는 Lean 4 실행 파일 |
| `HASKELL_AGENT_LEAN_PROJECT` | (없음) | 빌드된 Lake 프로젝트 디렉터리. 주면 그 라이브러리를 가져와 검사한다(제한 120초 · 16 GiB) |
| `HASKELL_AGENT_LEAN_IMPORTS` | `Mathlib` | 프로젝트에서 가져올 모듈(쉼표나 공백으로 구분). 프로젝트를 줄 때만 쓴다 |
| `HASKELL_AGENT_CHECK_TIMEOUT` | `600` | `/check` 명령과 `/property` 테스트의 제한 시간(초) |
| `HASKELL_AGENT_DOMAINS` | `min 8 (프로세서 수 - 1)` | 병렬 작업의 워커 수 (`0`이면 순차 실행) |
| `HASKELL_AGENT_GHC` | `9.10.3` | `scripts/`가 요구하는 GHC 버전 |
| `HASKELL_AGENT_SIGN_IDENTITY` | (없음) | `scripts/release.sh`의 macOS 설치 파일 서명 ID |

## 프로젝트 구조

cabal **워크스페이스(모노레포)** 다. 바운디드 컨텍스트와 Clean Architecture 계층마다 cabal 패키지가 하나씩 있고, `cabal.project`가 이들을 묶는다. 패키지의 `build-depends`가 곧 계층 경계다.

```
.
├── cabal.project                워크스페이스 구성원, -Werror, 테스트 활성화
├── cabal.project.freeze         의존성 버전 고정
├── cabal.project.liquid(.freeze) LiquidHaskell 검증용 구성과 버전 고정
├── Makefile
├── fourmolu.yaml · .hlint.yaml  포맷 · 린트 설정
├── docs/design.md               설계 문서
├── scripts/                     run.sh · run.ps1 · release.sh · common.sh(공용 함수)
├── bench/                       패키지 haskell-agent-bench: 성능 측정 (make bench)
├── tests/architecture/          패키지 haskell-agent-architecture: 의존성 방향 · 순수성 · 주석 금지(`{-@ @-}` 명세 제외) 규칙 검사
└── packages/
    ├── kernel/                  haskell-agent-kernel          공유 커널: Provider, Error, Event, ToolActivity, VerificationActivity
    ├── identity/                haskell-agent-identity        "계정" 컨텍스트: AuthStatus, LoginPolicy, Model, SignIn
    ├── chat/                    haskell-agent-chat            "대화" 컨텍스트: Prompt, Interaction, Conversation, Turn, 권한 정책
    ├── reasoning/               haskell-agent-reasoning       "검증" 컨텍스트: Claim, Statement, Proof, Policy, Verification
    ├── protocol/                haskell-agent-protocol        순수 와이어 · 파일 코덱 + 제공자별 턴 상태 머신
    ├── application/             haskell-agent-application     DCI 역할(Roles/)과 컨텍스트(Contexts/), Operation
    ├── infrastructure/          haskell-agent-infrastructure  부수효과 어댑터: 프로세스, 프로필, RPC, 제공자별 계정 · 채팅
    │   ├── fake/                테스트용 가짜 런타임 실행 파일
    │   └── lean/                실제 Lean으로 도는 테스트 스위트
    ├── presentation/            haskell-agent-presentation    순수 TUI (Elm 방식 model / update / view)
    ├── testkit/                 haskell-agent-testkit         테스트 스위트들이 함께 쓰는 단언 도우미 (ok, checkError)
    └── main/                    haskell-agent                 조합 루트. 유일한 공개 실행 파일 (app/Main.hs, app/Terminal.hs)
```

라이브러리 패키지는 `<패키지>.cabal`, `src/`(소스), `test/`(tasty)를 가진다. 패키지 하나만 다루려면 이름을 준다.

```bash
cabal build haskell-agent-chat
```

```bash
cabal test haskell-agent-reasoning
```

### 의존성 방향

```
                    main (app, 부수효과: IO · 스레드 · 터미널)
                   ╱        │          ╲
       infrastructure   presentation    application
        │      │  ╲          │         ╱
        │  protocol ╲        │        ╱
        │      │     ╲       │       ╱
        └──────┴──▶ identity   chat ◀─┘
                         ╲    ╱
                         kernel
```

- 의존성은 모두 안쪽(`kernel`)을 향하고, `identity`와 `chat`은 서로 모른다.
- `kernel` · `identity` · `chat` · `reasoning` · `protocol` · `application` · `presentation`은 순수하다. 소스에 `IO` · `IORef` · `MVar` · `STM` · `unsafePerformIO`가 나오지 않고, `async` · `stm` · `process` · `unix` 같은 패키지에 의존하지 않는다.
- 부수효과는 `infrastructure`와 `main`에만 있다.
- 이 규칙은 [tests/architecture/Main.hs](tests/architecture/Main.hs)가 `cabal.project`, 각 패키지의 `.cabal` 파일, 소스를 스캔해 강제한다.
- 소스에는 주석을 쓰지 않고(아키텍처 테스트가 검사한다), 모든 모듈은 export 목록으로 공개 표면을 제한한다(`-Wmissing-export-lists` + `-Werror`).

## 주요 모듈

장기 실행 흐름은 모두 **ADT 상태 머신 + 순수 전이 함수**(`step :: State -> Input -> (State, [Command])`)로 표현하고, `infrastructure`의 어댑터는 그 명령을 실행하는 해석기 역할만 한다.

| 모듈 | 패키지 | 역할 |
| --- | --- | --- |
| `Kernel.Provider` | kernel | `Claude \| Codex \| Antigravity` |
| `Kernel.Error`, `Kernel.Event` | kernel | 경계를 넘는 오류(`Either Error`)와 에이전트 이벤트 |
| `Identity.SignIn` | identity | 로그인 상태 머신 (`AwaitingLink` → `LinkShown` → `Verifying` → `SignedIn \| Failed`) |
| `Chat.Conversation` | chat | 대화 애그리거트 루트 (세션 ID, 프롬프트 옵션) |
| `Chat.Turn` | chat | 턴 상태 머신 (`Streaming` → `Completed \| Failed`) |
| `Protocol.ClaudeTurn` / `CodexTurn` / `AntigravityTurn` | protocol | 제공자별 턴 상태 머신. 와이어 메시지를 도메인 신호로 번역한다 |
| `Protocol.ClaudeProtocol` / `CodexProtocol` / `AntigravityProtocol` | protocol | JSON 인코딩 · 디코딩 |
| `Application.Roles.*` | application | `AccountKeeper m`, `Agent m`, `Operator m`, `Authorizer m`, `Shell m`, `Navigator m`, `Chronicle m` 역할 레코드 |
| `Application.Contexts.RunCommand` · `ChangeDirectory` · `KeepHistory` | application | `!명령` · `/shell`, `/cd`와 Tab 완성, 질문 이력을 각각 `Shell` · `Navigator` · `Chronicle` 역할로 수행한다. 이력을 남길지는 `Keeping`(`Kept` · `Forgotten`)이 정한다 |
| `Application.Contexts.*` | application | 유스케이스: `SignIn.run`, `ManageAccount.{status,logout,models}`, `TakeTurn.run` |
| `Application.Operation` | application | 작업 수명주기 (`Idle` → `Running` ⇄ `Asking`) |
| `Application.Settings` | application | 명령줄 인자와 환경 변수를 실행 설정 값으로 해석(순수). 조합 루트는 읽어서 넘기기만 한다 |
| `Infrastructure.*Account` / `*Chat` | infrastructure | 제공자별 `AccountKeeper IO` · `Agent IO` 구현 |
| `Infrastructure.Scope`, `Operation` | infrastructure | 자원 수명 범위(정리 동작 등록)와 제한 시간 |
| `Infrastructure.Process`, `Profile`, `Rpc` | infrastructure | 자식 프로세스 구동, 격리 프로필과 잠금, JSON-RPC 클라이언트 |
| `Protocol.SystemPromptFile` | protocol | `system-prompt.md` 바이트를 디코딩 · 검증한다(순수) |
| `Infrastructure.SystemPrompt` | infrastructure | 프로필의 `system-prompt.md`를 읽어 `Prompt.withStandingInstructions`로 싣는다 |
| `Protocol.HistoryLog` | protocol | 이력 항목 인코딩, UTC 시각 문자열(`time`의 ISO 8601 형식), 최근 항목 추리기(순수) |
| `Infrastructure.History` | infrastructure | 프로필의 `history.jsonl`에 질문을 덧붙이고 끝부분을 읽는다 |
| `Protocol.ExecutablePath` | protocol | `PATH`에서 실행 파일 후보 경로 계산(순수). `Infrastructure.Executable`이 실제 파일을 확인한다 |
| `Infrastructure.LineChannel`, `JsonConnection` | infrastructure | 자식 프로세스 출력의 줄 단위 채널, 그 위의 JSON 송수신 |
| `Infrastructure.RuntimeContext` | infrastructure | 프로필 · 실행 파일 · 작업 디렉터리 · 제한 시간을 묶은 실행 문맥 |
| `Protocol.WorkPath` | protocol | 요청한 작업 디렉터리의 경로 계산(순수): `~`와 상대 경로를 푼다 |
| `Infrastructure.WorkDirectory` | infrastructure | `Navigator IO` 구현: `Protocol.WorkPath`가 계산한 경로를 정규화하고 실제로 있는 디렉터리인지 확인한다 |
| `Infrastructure.Shell` | infrastructure | `!명령`을 `/bin/sh -c`로 실행해 출력 줄을 넘겨주고 종료 상태를 돌려준다. `/shell`용으로 사용자의 셸을 터미널에 직접 붙여 실행한다 |
| `Infrastructure.Parallel` | infrastructure | 스파크 기반 순수 병렬 `map`, 큰 JSON 줄(64 KiB 이상)의 별도 스레드 디코딩 |
| `Reasoning.ProjectCheck` | reasoning | 프로젝트 검사 명령과 판정(종료 상태 → `Passed`·`Broken`·`Overran`), 에이전트에게 보낼 실패 보고 |
| `Reasoning.Repair` | reasoning | 자동 수리의 상태 머신(`Resting` ⇄ `Mending{attempt}`), 시도 횟수 값 객체, 수리 요청문 |
| `Kernel.ToolActivity` | kernel | 도구 활동, 그 대상(`subject`: 실행한 명령이나 파일), 셸 명령이면 명령 전문(`command`)과 결과로 받은 출력(`output`), 파일에 미치는 영향(`Inspects` · `Edits [경로]` · `Unclear`) |
| `Reasoning.PropertyTest` | reasoning | 속성 테스트의 실행 방법·프로그램 값 객체, 요청문, 판정(`Unrefuted`·`Countered`·`Untested`) |
| `Application.Contexts.TestProperty` | application | 테스트 초안 → 승인 → `Prober m` 역할로 실행 → 판정 이벤트 |
| `Infrastructure.PropertyTest` | infrastructure | `Prober IO` 구현: 파일을 배타적으로 만들어 실행하고 지운다 |
| `Application.Contexts.CheckProject` | application | 검사 명령을 `Checker m` 역할로 실행하고 판정을 이벤트로 낸다 |
| `Infrastructure.ProjectCheck` | infrastructure | `Checker IO` 구현: 명령을 작업 디렉터리에서 실행하고 출력 끝부분, 종료 상태, 걸린 시간을 모은다 |
| `Presentation.App` | presentation | `update :: Model -> Message -> (Model, [Action])`. 메시지를 아래 모듈로 나눠 보내는 진입점이고, 바깥에서는 이 모듈만 쓴다 |
| `Presentation.Model` | presentation | UI 상태 머신의 타입(`Model`·`Message`·`Action`·`Phase`·`Dialog`)과 기본 연산(알림 추가, 작업 시작) |
| `Presentation.Composer` | presentation | 입력 줄 상태(편집기 · 이력 · 이력 위치 · 마지막으로 지운 텍스트)와 그 전이 |
| `Presentation.Inspection` | presentation | 검사 · 수리 상태(검사 명령, 이번 턴에 고친 파일, 검사 빚, 보고, 수리 루프)와 그 전이 |
| `Presentation.Input` | presentation | 키·붙여넣기·휠 → 편집, 이력, 스크롤, 제출 |
| `Presentation.Execute` | presentation | 명령 실행: 세션·제공자·권한 설정, 메시지 전송, 작업 디렉터리 변경 |
| `Presentation.Dialog` | presentation | 승인·질문 대화상자: 열기, 응답, 스크롤, 화면에 보일 줄 계산 |
| `Presentation.PathCompletion` | presentation | `/cd` 경로 완성의 판단(순수): 후보 없음 · 하나로 채움 · 공통 부분까지 좁힘 |
| `Presentation.Pane` | presentation | 명령 실행 기록 Pane(순수): 실행(`Run`: 누가 · 명령 · 출력 · 상태) 목록, 제어 문자열 제거, 스크롤, 화면 분할 방식(`Whole` · `Side` · `Below`), 실패 보고문 |
| `Presentation.Ansi` | presentation | 출력 한 줄의 색 지정(SGR)을 해석해 색 조각으로 나눈다(순수). 줄을 넘어 이어지는 색 상태를 `Paint`로 들고 다닌다 |
| `Presentation.ShellSyntax` | presentation | 명령줄의 낱말 구분과, 색이 없는 출력 줄에 대한 강조 규칙(순수) |
| `Presentation.Console` | presentation | `!명령` · `/pane` · `/shell`의 전이: Pane 열기, 출력 반영, 종료 결과 알림과 실패 보고 전달, 에이전트가 실행한 명령의 기록 |
| `Presentation.Checks` | presentation | 검증·프로젝트 검사·속성 테스트·자동 수리의 설정과 결과 반영 |
| `Presentation.View`, `Layout`, `Transcript` | presentation | 화면 렌더링, 줄바꿈 캐시 |
| `Presentation.Markdown` | presentation | 어시스턴트 답변의 Markdown 구문 강조(줄 단위, 코드 블록 상태를 줄 사이로 전달) |
| `Presentation.Org` | presentation | 어시스턴트 답변의 Org-mode 구문 강조(같은 줄 단위 인터페이스) |
| `Presentation.Highlight`, `Syntax` | presentation | 두 강조기가 함께 쓰는 스타일 · 구간 타입, 답변 형식에 따른 강조기 선택 |
| `Presentation.Command` | presentation | 슬래시 명령 파싱과 도움말 |
| `Presentation.Editor`, `Approval` | presentation | 입력 줄 편집기, 승인 · 질문 대화상자의 문구와 응답 해석 |

## 주요 의존성

| 패키지 | 용도 |
| --- | --- |
| `aeson` | JSON 인코딩 · 디코딩 |
| `vty`, `vty-crossplatform` | 터미널 이미지와 키 타입(순수), 터미널 입출력(`main` 전용) |
| `async`, `stm` | 스레드, 취소, 경계 있는 큐 |
| `process`, `unix` | 자식 프로세스와 프로세스 그룹, 파일 잠금, 신호 |
| `parallel`, `deepseq` | 스파크 기반 병렬 `map`, 디코딩 결과 완전 평가 |
| `text`, `bytestring`, `containers`, `transformers`, `directory`, `filepath` | 기본 자료형과 유틸리티 |
| `time` | 이력의 UTC 시각 문자열, 테스트 |
| `tasty`, `tasty-hunit`, `tasty-quickcheck` | 테스트 |
| `fourmolu`, `hlint` | 포맷, 린트 (별도 설치) |

## 테스트

```bash
make test
```

| 대상 | 방식 |
| --- | --- |
| kernel · identity · chat | 단위 테스트. 상태 머신은 신호 열을 접어 결과를 비교한다 |
| protocol | 녹화한 JSONL 픽스처(`packages/protocol/test/fixtures/`)로 프로세스 없이 코덱과 턴 상태 머신을 검증한다 |
| application | 가짜 역할 구현으로 컨텍스트를 검증한다 |
| infrastructure | 시나리오를 재생하는 가짜 런타임 실행 파일(`packages/infrastructure/fake/Main.hs`)로 통합 테스트한다 |
| presentation | 명령 파싱, 편집기, `App.update`, `View.render` 순수 테스트. 줄바꿈 캐시는 QuickCheck 2,000건으로 검증한다 |
| architecture | 워크스페이스 구성, 의존성 방향, 순수성, export 목록, 주석 금지(`{-@ @-}` 명세 제외) 규칙 검사 |

실제 계정을 쓰는 확인은 `make run`으로 TUI를 열어 `/login`과 메시지 전송을 직접 해 본다.

## 라이선스

BSD-3-Clause. [LICENSE](LICENSE)를 참고한다.
| 키 | 동작 |
| --- | --- |
| Enter | 전송. 대화 기록이나 Pane을 읽는 중이면 입력 줄로 돌아간다 |
| C-x o | 포커스를 입력 줄 → 대화 기록 → 출력 Pane → 입력 줄 순으로 옮긴다 (Pane이 없으면 둘 사이). 포커스가 있는 영역은 상태 줄에 `[Conversation]` · `[Pane]`으로, Pane 제목 줄은 청록색으로 표시된다 |
| C-x 1, C-x 0 | 출력 Pane 닫기 (`/pane`으로 다시 연다) |
| C-x C-c | 종료 |
| C-g | 대화상자가 있으면 거절 → 작업 중이면 취소 → 아니면 입력 줄로 돌아가기. 누르다 만 `C-x` · `ESC`도 취소한다 |
| C-v / M-v | 포커스가 있는 영역을 한 쪽 아래 / 위로. 입력 줄에 있을 때는 대화 기록이 대상이다 |
| M-< / M-> | 포커스가 있는 영역의 맨 처음 / 맨 끝 |
| C-n / C-p, ↓ / ↑ | 읽는 중에는 한 줄 아래 / 위, 입력 줄에서는 이전 입력 불러오기 (지난 실행에서 보낸 질문 포함) |
| C-M-v | 다른 영역을 한 쪽 아래로 (입력 줄 · 대화 기록에서는 Pane, Pane에서는 대화 기록) |
| C-l | 대화 기록과 Pane을 모두 맨 끝으로 |
| Ctrl-C | 대화상자가 있으면 거절 → 작업 중이면 취소 → 입력이 있으면 지우기 → 아니면 종료 |
| Ctrl-D | 입력이 비어 있고 작업 중이 아니면 종료, 입력이 있으면 커서 위치의 글자 삭제 |
| PgUp / PgDn | 포커스가 있는 영역 스크롤 (대화 기록은 반 화면씩) |
| 마우스 휠 | 포인터 아래 영역을 스크롤한다. 대화 기록 위에서는 대화 기록, 출력 Pane 위에서는 Pane (한 칸에 3줄) |
| Home / End | 입력 줄이 비어 있거나 읽는 중일 때 맨 처음 / 맨 끝으로. End는 대화 기록과 Pane을 모두 맨 끝으로 되돌린다. 입력 중에는 줄 편집 |
| Alt-PgUp / Alt-PgDn, Alt-↑ / Alt-↓ | 포커스를 옮기지 않고 다른 영역 스크롤 (↑/↓는 한 줄씩). Shift-PgUp/PgDn도 받지만 많은 터미널이 자체 스크롤에 써서 앱에 전달하지 않는다 |
| Tab | `/cd ` 뒤의 디렉터리 이름 완성. 후보가 하나면 채우고, 여럿이면 공통 부분까지 채운 뒤 후보를 보여 준다. 그 밖의 입력에서는 공백 한 칸 |
| C-a / C-e, C-b / C-f, M-b / M-f | 입력 줄에서 줄 처음 / 끝, 한 글자, 한 단어 이동 (← / → / Home / End, Alt-← / Alt-→도 된다) |
| C-d, M-d, M-DEL, C-k, C-u, C-w | 글자 삭제, 뒤 단어 · 앞 단어 지우기, 줄 끝까지 · 줄 처음까지 지우기, 공백 단위로 앞 단어 지우기 (C-u · C-w는 readline 방식) |
| C-y, C-t | 마지막으로 지운 텍스트 붙이기, 앞뒤 글자 바꾸기 |

스크롤해서 지난 내용을 보고 있으면 상태 줄에 `↑ N lines up`이 나오고(작업 중에도), Pane은 제목 줄에 `N lines up`이 나온다. 그동안 새 내용이 와도 보던 자리가 유지된다. 메시지를 보내면 대화 기록은 맨 끝으로 돌아간다.

마우스 휠을 받으려고 마우스 보고 모드를 켜므로, 텍스트를 선택해 복사할 때는 수정 키를 누른 채 드래그한다(iTerm2 · Terminal.app은 Option, 그 밖의 터미널은 대개 Shift).

도구 승인 대화상자에서는 `y`로 허용, `n` · Enter · Esc로 거절한다. 대화상자가 뜬 직후 0.5초 동안은 미리 친 키를 받지 않는다. 요청 내용이 화면보다 길면 PgUp/PgDn이나 마우스 휠로 넘겨 보며, 끝까지 본 뒤에만 허용할 수 있다. 방향 제어·폭 0 문자는 `<U+202E>`처럼 표기된다. 에이전트가 질문을 하면 선택지 번호나 직접 쓴 답을 입력하고 Enter로 보내며, Esc로 취소한다. 붙여넣은 텍스트는 승인 대화상자에 영향을 주지 않고, 줄바꿈과 탭은 공백으로 바뀐다.

## 명령 실행과 셸

- `!cabal build all`처럼 `!` 뒤에 명령을 쓰면 작업 디렉터리에서 `/bin/sh -c`로 실행한다. 표준 출력과 표준 오류가 줄 단위로 Pane에 나타난다. Pane은 실행 기록이다. 실행마다 `! 명령 · 상태`(내가 실행) 또는 `● 명령 · 상태`(에이전트가 실행) 머리줄이 붙고 그 아래에 출력이 이어진다. 상태는 `running` · `exit N` · `cancelled` · `timed out`(내 명령), `running` · `exit N` · `done` · `failed`(에이전트의 명령)이다.
- 화면 폭이 100칸 이상이면 Pane이 오른쪽(폭의 2/5)에, 그보다 좁으면 대화 기록 아래(높이의 약 1/3)에 놓인다. `/pane`으로 숨기거나 다시 보이고, `C-x o`로 포커스를 옮겨 Emacs 키로 스크롤한다. 뒤로 스크롤해 둔 동안에는 새 출력이 와도 보던 자리가 유지된다.
- 실행 중에는 다른 작업처럼 Ctrl-C로 취소한다. 제한 시간은 1800초이고, 취소·시간 초과 시 프로세스 그룹 전체를 정리한다. 명령의 표준 입력은 닫혀 있으므로 입력을 기다리는 프로그램은 `/shell`에서 실행한다.
- 색은 세 가지로 입힌다.
  - **프로그램이 낸 색**: 출력에 든 색 지정(SGR: 기본 16색, 256색, 24비트 색, 굵게 · 흐리게 · 기울임 · 밑줄 · 반전)을 그대로 보인다. `!명령`에는 `FORCE_COLOR=1`과 `CLICOLOR_FORCE=1`을 넘겨 색을 켜 달라고 한다. 출력이 터미널이 아닌 파이프라서 이 변수를 따르지 않는 프로그램(`git`, `ls`, `grep` 등)은 색이 없다. `NO_COLOR`가 설정돼 있으면 넘기지 않는다.
  - **명령줄**: 머리줄의 명령에서 프로그램 이름(굵게), 옵션(노랑), 따옴표 문자열(초록), 변수와 `이름=값`(청록), `|` · `;` · `&&` · `>` 같은 연산자(자홍)를 구분하고, 상태는 성공이면 초록, 실패면 빨강, 실행 중 · 중단이면 노랑이다.
  - **색이 없는 출력**: 프로그램이 색을 내지 않은 줄에만 가벼운 규칙을 적용한다. `error:` · `fatal:` · `FAILED` 등이 든 줄은 빨강, `warning:` · `WARN`은 노랑, 줄 앞의 `파일:줄:열:` 위치는 굵게, `@@ ` 줄이 한 번 나온 뒤의 `+` · `-` 줄은 초록 · 빨강이다. 추측이므로 틀릴 수 있다.
- 커서 이동 같은 그 밖의 터미널 제어 문자열은 지운다. `\r`로 덮어쓰는 진행 표시는 마지막 내용만 남는다. 출력은 실행마다 최근 2000줄, 실행은 최근 50개까지 보관한다.
- 명령이 0이 아닌 상태로 끝나면 출력 끝부분(글자가 있는 마지막 20줄)을 다음 메시지와 함께 에이전트에게 넘긴다. 그래서 `!cabal test all`이 실패한 뒤 "고쳐 줘"라고만 써도 된다. 성공하거나 취소한 명령의 출력은 넘기지 않는다.
- 에이전트가 실행한 셸 명령도 Pane에 기록된다. 런타임이 명령을 직접 실행하고 알려 주는 만큼만 보이므로 제공자마다 다르다.

  | 제공자 | 출력이 나타나는 때 | 끝난 뒤 상태 |
  | --- | --- | --- |
  | Claude (`Bash` 도구) | 명령이 끝났을 때 한꺼번에 | `done` · `failed` |
  | Codex (`commandExecution`) | 실행 중에 조각 단위로 | `exit N` |
  | Antigravity (`execute` 도구) | 명령이 끝났을 때 한꺼번에 | `exit N` |

  에이전트가 명령을 실행하면 Pane이 저절로 열린다. `/pane`으로 닫아도 다음 명령에 다시 열리므로, 계속 닫아 두려면 `/pane off`를 쓴다(기록은 계속되고 `/pane`으로 볼 수 있다). `/pane auto`로 되돌린다. Read · Edit 같은 다른 도구의 결과는 넣지 않는다.
- `/shell`은 TUI를 잠시 끄고 `$SHELL`(없으면 `/bin/sh`)을 작업 디렉터리에서 연다. 에디터나 `git`처럼 터미널 전체가 필요한 일을 하고 `exit`하면 화면이 그대로 돌아온다. 셸에서 한 일은 에이전트에게 전달되지 않는다.
- `!명령`과 `/shell`은 에이전트 런타임과 달리 실행한 환경 변수를 그대로 물려받고, 런타임의 권한 정책과 무관하게 내 권한으로 실행된다.

## 주장 검증 (`/prove`)

`/prove 주장`은 에이전트의 답을 Lean 4로 검사한다. 에이전트가 주장을 Lean 명제로 옮기면 그 명제가 주장과 같은 뜻인지 사용자에게 묻고, 승인하면 에이전트가 쓴 증명을 Lean이 검사한다. 거부된 증명은 Lean의 진단과 함께 에이전트에게 돌려보내 최대 3번 시도한다. `✔ Verified`는 Lean이 증명을 받아들였고 허용한 공리(`propext`, `Classical.choice`, `Quot.sound`)만 썼다는 뜻이다. 명제가 거짓이면 에이전트는 부정 명제를 증명할 수 있고, Lean이 그것을 받아들이면 `✘ Refuted`로 표시한다. 어느 쪽도 증명하지 못하면 `✘ Unverified`다.

- Lean은 증명이 **명제**에 맞는지만 확인한다. 명제가 주장과 같은 뜻인지는 승인 대화상자에서 직접 판단해야 한다.
- 기본은 코어 Lean이다(자연수·명제 논리 수준). `HASKELL_AGENT_LEAN_PROJECT`에 **이미 빌드한** Lake 프로젝트를 지정하면 그 프로젝트의 라이브러리(기본 `Mathlib`)를 가져와 실수·대수 등의 주장도 검사한다. 프로젝트를 빌드하지는 않으므로 먼저 `lake exe cache get`이나 `lake build`를 해 두어야 한다. 첫 검사는 Mathlib을 읽느라 20초쯤 걸릴 수 있고 이후는 검사당 3초쯤이다.
- Lean은 `bwrap`으로 격리해 실행한다(네트워크 없음, 홈 디렉터리 숨김). `bwrap`이 없거나 격리를 시작하지 못하면 **실행을 거부**한다. 격리 없이 쓰려면 `HASKELL_AGENT_SANDBOX=off`로 실행하고, 그때는 그 사실을 알린다.
- 프로젝트 검사(`/check`)와 속성 테스트(`/property`)도 같은 방식으로 격리한다. 네트워크가 없고, 작업 디렉터리에 쓴 것만 남는다. 홈 디렉터리는 쓸 수 있는 것처럼 보이지만 쓴 내용은 명령이 끝나면 버려진다(빌드 도구가 캐시·로그를 쓸 수 있게 하기 위해서다). `/tmp`와 `/run`은 비어 있다. 환경 변수는 런타임과 같은 허용 목록만 넘기므로 `JAVA_HOME`, `GOPATH`, `VIRTUAL_ENV` 같은 변수가 필요하면 `HASKELL_AGENT_PASS_ENV`에 적는다. 네트워크가 필요한 검사는 `HASKELL_AGENT_SANDBOX=off`로만 돌릴 수 있다. `!명령`과 `/shell`은 사용자가 직접 실행하는 것이라 격리하지 않는다.
- 실제 Claude · Codex · Antigravity 계정으로 코어 Lean과 Mathlib 양쪽에서 확인했다. `/prove`가 도는 동안 에이전트가 도구나 명령을 쓰겠다고 하면 묻지 않고 거절한다. 사용자에게 묻는 것은 명제 승인 하나다.

코드에 대한 주장도 `/prove`로 다룰 수 있다(예: `/prove the Haskell function rev [] = [] ; rev (x:xs) = rev xs ++ [x] satisfies rev (rev xs) = xs`). 에이전트가 코드를 Lean 정의로 옮기고, 승인 대화상자가 정의와 명제를 함께 보여 준다. 이때 Lean이 보증하는 것은 **승인한 Lean 정의**의 성질이지 원래 코드의 성질이 아니다. 정의가 원래 코드와 같은지는 승인할 때 직접 확인해야 하고, 결과 줄에도 그 사실이 표시된다. 순수 함수의 성질에만 맞다.

일반 대화에서도 검사한다. 답이 Lean으로 쓸 수 있는 수학적 명제에 기대면 에이전트가 답 끝에 `claim` 블록(명제와 증명)을 붙이고, 하네스가 그것을 Lean으로 검사해 답 아래에 `✔ Lean-checked` 또는 `✘ Not checked`를 보인다. 기본 모드(`/verify on`)는 답에 든 블록만 검사한다. `/verify ask`로 바꾸면 블록이 없는 답에 한 번 되물어 받은 블록을 검사한다. 아예 끄려면 `/verify off`.

- `Lean-checked`는 `Verified`보다 약하다. 명제를 고른 것이 에이전트이고 사용자가 확인하지 않았다. 화면에 보이는 그 명제가 참이라는 것만 뜻한다.
- 기본 모드에서는 에이전트가 블록을 붙이지 않으면 아무것도 검사하지 않는다(예: Codex는 "두 문장으로 답하라" 같은 제약이 있으면 생략했다). 표시가 없다는 것은 "틀렸다"가 아니라 검사하지 않았다는 뜻이다.
- `ask` 모드는 블록 없는 답마다 턴을 하나 더 쓴다. 수학과 무관한 대화에서는 턴 수가 두 배가 된다.

자세한 설계는 [docs/design.md](docs/design.md) 14절에 있다.

## 시스템 프롬프트

각 런타임은 자체 기본 시스템 프롬프트를 쓴다. 제공자 프로필 디렉터리에 `system-prompt.md`를 두면 그 내용을 덧붙인다. 파일은 매 턴 시작 시 읽으므로 고친 내용은 재시작 없이 다음 턴부터 적용된다.

```
~/.haskell-agent/claude/system-prompt.md
~/.haskell-agent/codex/system-prompt.md
~/.haskell-agent/antigravity/system-prompt.md
```

| 제공자 | 전달 방식 | 세션 재개 시 |
| --- | --- | --- |
| Claude | `claude -p --append-system-prompt=<내용>` (기본 프롬프트 뒤에 추가) | Claude가 대화 첫 요청의 시스템 프롬프트를 기록해 재사용하므로, 파일을 고쳐도 새 대화부터 반영된다 |
| Codex | `thread/start` · `thread/resume`의 `developerInstructions` | 재개할 때도 현재 파일 내용을 다시 보낸다 |
| Antigravity | ACP에 해당 필드가 없어 새 세션의 첫 메시지 앞에 `<system-instructions>…</system-instructions>`로 붙인다 | 이미 대화 기록에 있으므로 다시 붙이지 않는다 |

- 파일이 없거나 공백뿐이면 런타임 기본값을 그대로 쓴다. 앞뒤 공백은 잘라낸다.
- UTF-8이어야 하고 최대 64 KiB이며 NUL 문자를 쓸 수 없다. 조건에 맞지 않으면 런타임을 띄우기 전에 오류로 턴을 멈춘다.
- `HASKELL_AGENT_HOME`을 바꾸면 그 루트 아래의 `<provider>/system-prompt.md`를 읽는다.

## 질문 이력

에이전트에 보낸 질문은 전송 직후 제공자 프로필의 `history.jsonl`(권한 0600)에 한 줄씩 덧붙는다. 응답을 기다리다 취소하거나 앱이 죽어도 질문은 남는다. 슬래시 명령과 에이전트의 답변은 저장하지 않는다.

```
~/.haskell-agent/claude/history.jsonl
~/.haskell-agent/codex/history.jsonl
~/.haskell-agent/antigravity/history.jsonl
```

```json
{"time":"2026-12-02T10:15:30Z","session":"0199a213-…","cwd":"/Users/me/project","text":"질문 내용"}
```

- `time`은 UTC, `session`은 보낼 때의 세션 ID(새 세션의 첫 질문은 `null`), `cwd`는 보낼 때의 작업 디렉터리다.
- 시작할 때와 `/provider`로 바꿀 때 그 제공자의 최근 1000개를 읽어 ↑/↓ 이력으로 쓴다. 연달아 같은 질문은 하나로 합치고, 파일 끝 4 MiB만 읽는다.
- 일반 텍스트 파일이므로 직접 읽거나 고쳐도 된다. 해석할 수 없는 줄은 건너뛴다. 파일은 자동으로 줄어들지 않으니 필요하면 직접 정리한다.
  ```bash
  jq -r '.text' ~/.haskell-agent/claude/history.jsonl | tail -20
  ```
- 질문에 붙여넣은 비밀번호나 토큰도 평문으로 남는다. `HASKELL_AGENT_HISTORY=off`로 실행하면 이력을 읽지도 쓰지도 않는다.

## 프로젝트 검사 (`/check`)

에이전트가 코드를 고친 뒤 "테스트가 통과한다"고 말해도 그것은 모델의 말이다. `/check 명령`으로 검사 명령을 정해 두면, 에이전트가 파일을 바꿨을 수 있는 턴이 끝날 때마다 하네스가 그 명령을 직접 실행하고 종료 상태로 판정을 보인다.

```
/check cabal test all
```

- `✔ Check passed`는 명령이 종료 상태 0으로 끝났다는 뜻이고, `✘ Check failed`는 그 밖의 종료 상태다(출력의 끝 20줄을 함께 보인다). 제한 시간(기본 600초)을 넘기면 `✘ Check did not finish`다.
- 자동 실행의 기준은 도구가 파일에 미치는 영향이다. 파일을 고치는 도구(Claude의 `Edit`·`Write`, Codex의 `fileChange`, Antigravity의 `edit`·`delete`·`move`)나 영향을 알 수 없는 도구(셸 명령, MCP 도구 등)가 완료된 턴 뒤에만 돈다. 읽기·검색만 한 턴 뒤에는 돌지 않는다. 고친 파일을 런타임이 알려 주면 도구 줄(`• Edit completed · calc.py`)과 검사 직전의 `Files changed in this turn: …` 안내에 보인다.
- 실패한 검사의 출력은 다음에 보내는 메시지 하나에 붙어 에이전트에게 전달된다. 그래서 "고쳐줘"라고만 써도 에이전트가 무엇이 실패했는지 안다. 출력에 `파일:줄[:열]`이나 Python의 `File "…", line N` 꼴이 있으면 그 위치를 최대 12개 뽑아 함께 보낸다(화면에 보이는 끝 20줄 밖에 있던 것도 포함한다).
- 명령은 셸 없이 실행한다. 첫 낱말이 프로그램이고 나머지가 인자다. `&&`나 파이프가 필요하면 스크립트 파일로 만들어 그 경로를 준다.
- 명령은 **격리 없이 사용자 권한으로** 작업 디렉터리에서 실행된다. 검사를 켜면 에이전트가 고친 코드가 확인 없이 테스트로 실행되므로, 신뢰하지 않는 저장소에서는 켜지 않는다.
- "통과"는 테스트가 다루는 경우에 대해서만 말한다. 에이전트가 테스트를 약하게 고쳐도 통과로 뜬다.
- 명령은 실행하는 동안만 유지된다.

### 자동 수리 (`/repair`)

```
/check cabal test all
/repair 3
```

`/repair N`을 켜 두면 검사가 실패했을 때(자동 실행이든 `/check`로 직접 돌렸든) 하네스가 실패 보고를 붙인 수리 요청을 에이전트에게 보내고, 그 턴이 끝나면 검사를 다시 돌린다. 통과하거나 N번을 다 쓸 때까지 되풀이한다.

- `✔ Repaired · the check passes after 2 repair attempts by Claude`는 수리 턴 뒤에 하네스가 돌린 검사가 통과했다는 뜻이다. 에이전트의 말이 아니라 검사의 종료 상태다.
- `✘ Not repaired`는 두 경우다. 횟수를 다 쓰고도 실패했거나(이때 마지막 실패 보고는 다음에 보내는 메시지에 붙는다), 수리 턴이 파일을 하나도 바꾸지 않았다(같은 검사를 다시 돌려도 결과가 같으므로 멈춘다).
- 수리 턴은 보통 턴이다. 도구 요청은 평소의 승인 정책대로 사용자에게 묻고, Ctrl-C로 언제든 멈출 수 있다. 취소, 턴 실패, 검사 시간 초과, `/repair off`, `/check off`는 수리를 끝낸다.
- 수리 요청문은 화면에 안내 한 줄(`Repair attempt 1/3: …`)로만 보이고 질문 이력에는 남지 않는다. 요청문은 테스트를 약하게 고치거나 지우지 말라고 하지만 **하네스가 그것을 강제하지는 못한다.** 무엇이 바뀌었는지는 `Files changed in this turn` 안내와 저장소의 diff로 확인해야 한다.
- 기본은 꺼짐이다. 켜면 사용자가 시키지 않은 턴이 최대 N번 돌고 그만큼 사용량이 든다. 설정은 실행하는 동안만 유지된다.

## 반례 탐색 (`/property`)

`/prove`가 코드를 Lean 정의로 옮겨 증명한다면, `/property`는 **실제 코드를 직접 호출해** 주장을 깨는 입력을 찾는다.

```
/runner py python3
/property calc.py의 mean(values)는 어떤 정수 리스트를 주어도 예외를 일으키지 않는다
```

에이전트가 속성 테스트 프로그램을 쓰면 승인 대화상자가 그 전문을 보여 준다. 승인하면 하네스가 `haskell-agent-property.<확장자>`로 저장해 실행하고 지운다.

- `✘ Counterexample`은 테스트가 주장을 깨는 입력을 찾았다는 뜻이고 그 입력이 함께 표시된다. 다음 메시지에 붙어 에이전트에게 전달된다.
- `✔ No counterexample found`는 **증명이 아니다.** 승인한 그 테스트가 반례를 못 찾았다는 뜻일 뿐이다. 테스트를 쓴 것이 에이전트이므로, 승인할 때 테스트가 주장을 제대로 검사하는지 읽어야 한다.
- `✘ Not tested`는 테스트가 깨졌거나(가져오기 오류 등) 끝나지 않았다는 뜻이다.
- 프로그램은 **격리 없이 사용자 권한으로** 실행된다. 승인은 "실행해도 안전한가"에 대한 답이기도 하다. 화면보다 길면 끝까지 넘겨 본 뒤에만 승인할 수 있다.
- 같은 이름의 파일이 이미 있으면 덮어쓰지 않고 거절한다.

자세한 설계는 [docs/design.md](docs/design.md) 15절에 있다.

## 환경 변수

| 변수 | 기본값 | 용도 |
| --- | --- | --- |
| `HASKELL_AGENT_HOME` | `~/.haskell-agent` | 프로필 루트 (제공자별 `claude` / `codex` / `antigravity` 하위 디렉터리) |
| `HASKELL_AGENT_WORKDIR` | (실행한 디렉터리) | 에이전트의 작업 디렉터리. 명령줄 인자가 있으면 인자가 우선한다 |
| `HASKELL_AGENT_CLAUDE_EXECUTABLE` | `claude` | Claude 런타임 실행 파일 |
| `HASKELL_AGENT_CODEX_EXECUTABLE` | `codex` | Codex 런타임 실행 파일 |
| `HASKELL_AGENT_ANTIGRAVITY_EXECUTABLE` | `agy` | Antigravity 런타임 실행 파일 |
| `HASKELL_AGENT_PASS_ENV` | (없음) | 런타임과 프로젝트 검사에 추가로 넘길 환경 변수 이름(쉼표로 구분). 기본으로는 `PATH`·`HOME`·로캘·프록시 등 허용 목록만 넘긴다. `SSH_AUTH_SOCK`은 기본으로 넘기지 않으므로 에이전트가 SSH 키를 써야 하면 여기에 적는다 |
| `HASKELL_AGENT_SANDBOX` | (켜짐) | `off`이면 Lean, 프로젝트 검사, 속성 테스트를 격리 없이 사용자 권한으로 실행한다. 켜져 있는데 `bwrap`을 쓸 수 없으면 실행을 거부한다 |
| `HASKELL_AGENT_HISTORY` | (켜짐) | `off`이면 질문 이력을 읽지도 쓰지도 않는다 |
| `HASKELL_AGENT_LEAN_EXECUTABLE` | `lean` | `/prove`가 쓰는 Lean 4 실행 파일 |
| `HASKELL_AGENT_LEAN_PROJECT` | (없음) | 빌드된 Lake 프로젝트 디렉터리. 주면 그 라이브러리를 가져와 검사한다(제한 120초 · 16 GiB) |
| `HASKELL_AGENT_LEAN_IMPORTS` | `Mathlib` | 프로젝트에서 가져올 모듈(쉼표나 공백으로 구분). 프로젝트를 줄 때만 쓴다 |
| `HASKELL_AGENT_CHECK_TIMEOUT` | `600` | `/check` 명령과 `/property` 테스트의 제한 시간(초) |
| `HASKELL_AGENT_DOMAINS` | `min 8 (프로세서 수 - 1)` | 병렬 작업의 워커 수 (`0`이면 순차 실행) |
| `HASKELL_AGENT_GHC` | `9.10.3` | `scripts/`가 요구하는 GHC 버전 |
| `HASKELL_AGENT_SIGN_IDENTITY` | (없음) | `scripts/release.sh`의 macOS 설치 파일 서명 ID |

## 프로젝트 구조

cabal **워크스페이스(모노레포)** 다. 바운디드 컨텍스트와 Clean Architecture 계층마다 cabal 패키지가 하나씩 있고, `cabal.project`가 이들을 묶는다. 패키지의 `build-depends`가 곧 계층 경계다.

```
.
├── cabal.project                워크스페이스 구성원, -Werror, 테스트 활성화
├── cabal.project.freeze         의존성 버전 고정
├── cabal.project.liquid(.freeze) LiquidHaskell 검증용 구성과 버전 고정
├── Makefile
├── fourmolu.yaml · .hlint.yaml  포맷 · 린트 설정
├── docs/design.md               설계 문서
├── scripts/                     run.sh · run.ps1 · release.sh · common.sh(공용 함수)
├── bench/                       패키지 haskell-agent-bench: 성능 측정 (make bench)
├── tests/architecture/          패키지 haskell-agent-architecture: 의존성 방향 · 순수성 · 주석 금지(`{-@ @-}` 명세 제외) 규칙 검사
└── packages/
    ├── kernel/                  haskell-agent-kernel          공유 커널: Provider, Error, Event, ToolActivity, VerificationActivity
    ├── identity/                haskell-agent-identity        "계정" 컨텍스트: AuthStatus, LoginPolicy, Model, SignIn
    ├── chat/                    haskell-agent-chat            "대화" 컨텍스트: Prompt, Interaction, Conversation, Turn, 권한 정책
    ├── reasoning/               haskell-agent-reasoning       "검증" 컨텍스트: Claim, Statement, Proof, Policy, Verification
    ├── protocol/                haskell-agent-protocol        순수 와이어 · 파일 코덱 + 제공자별 턴 상태 머신
    ├── application/             haskell-agent-application     DCI 역할(Roles/)과 컨텍스트(Contexts/), Operation
    ├── infrastructure/          haskell-agent-infrastructure  부수효과 어댑터: 프로세스, 프로필, RPC, 제공자별 계정 · 채팅
    │   ├── fake/                테스트용 가짜 런타임 실행 파일
    │   └── lean/                실제 Lean으로 도는 테스트 스위트
    ├── presentation/            haskell-agent-presentation    순수 TUI (Elm 방식 model / update / view)
    ├── testkit/                 haskell-agent-testkit         테스트 스위트들이 함께 쓰는 단언 도우미 (ok, checkError)
    └── main/                    haskell-agent                 조합 루트. 유일한 공개 실행 파일 (app/Main.hs, app/Terminal.hs)
```

라이브러리 패키지는 `<패키지>.cabal`, `src/`(소스), `test/`(tasty)를 가진다. 패키지 하나만 다루려면 이름을 준다.

```bash
cabal build haskell-agent-chat
```

```bash
cabal test haskell-agent-reasoning
```

### 의존성 방향

```
                    main (app, 부수효과: IO · 스레드 · 터미널)
                   ╱        │          ╲
       infrastructure   presentation    application
        │      │  ╲          │         ╱
        │  protocol ╲        │        ╱
        │      │     ╲       │       ╱
        └──────┴──▶ identity   chat ◀─┘
                         ╲    ╱
                         kernel
```

- 의존성은 모두 안쪽(`kernel`)을 향하고, `identity`와 `chat`은 서로 모른다.
- `kernel` · `identity` · `chat` · `reasoning` · `protocol` · `application` · `presentation`은 순수하다. 소스에 `IO` · `IORef` · `MVar` · `STM` · `unsafePerformIO`가 나오지 않고, `async` · `stm` · `process` · `unix` 같은 패키지에 의존하지 않는다.
- 부수효과는 `infrastructure`와 `main`에만 있다.
- 이 규칙은 [tests/architecture/Main.hs](tests/architecture/Main.hs)가 `cabal.project`, 각 패키지의 `.cabal` 파일, 소스를 스캔해 강제한다.
- 소스에는 주석을 쓰지 않고(아키텍처 테스트가 검사한다), 모든 모듈은 export 목록으로 공개 표면을 제한한다(`-Wmissing-export-lists` + `-Werror`).

## 주요 모듈

장기 실행 흐름은 모두 **ADT 상태 머신 + 순수 전이 함수**(`step :: State -> Input -> (State, [Command])`)로 표현하고, `infrastructure`의 어댑터는 그 명령을 실행하는 해석기 역할만 한다.

| 모듈 | 패키지 | 역할 |
| --- | --- | --- |
| `Kernel.Provider` | kernel | `Claude \| Codex \| Antigravity` |
| `Kernel.Error`, `Kernel.Event` | kernel | 경계를 넘는 오류(`Either Error`)와 에이전트 이벤트 |
| `Identity.SignIn` | identity | 로그인 상태 머신 (`AwaitingLink` → `LinkShown` → `Verifying` → `SignedIn \| Failed`) |
| `Chat.Conversation` | chat | 대화 애그리거트 루트 (세션 ID, 프롬프트 옵션) |
| `Chat.Turn` | chat | 턴 상태 머신 (`Streaming` → `Completed \| Failed`) |
| `Protocol.ClaudeTurn` / `CodexTurn` / `AntigravityTurn` | protocol | 제공자별 턴 상태 머신. 와이어 메시지를 도메인 신호로 번역한다 |
| `Protocol.ClaudeProtocol` / `CodexProtocol` / `AntigravityProtocol` | protocol | JSON 인코딩 · 디코딩 |
| `Application.Roles.*` | application | `AccountKeeper m`, `Agent m`, `Operator m`, `Authorizer m`, `Shell m`, `Navigator m`, `Chronicle m` 역할 레코드 |
| `Application.Contexts.RunCommand` · `ChangeDirectory` · `KeepHistory` | application | `!명령` · `/shell`, `/cd`와 Tab 완성, 질문 이력을 각각 `Shell` · `Navigator` · `Chronicle` 역할로 수행한다. 이력을 남길지는 `Keeping`(`Kept` · `Forgotten`)이 정한다 |
| `Application.Contexts.*` | application | 유스케이스: `SignIn.run`, `ManageAccount.{status,logout,models}`, `TakeTurn.run` |
| `Application.Operation` | application | 작업 수명주기 (`Idle` → `Running` ⇄ `Asking`) |
| `Application.Settings` | application | 명령줄 인자와 환경 변수를 실행 설정 값으로 해석(순수). 조합 루트는 읽어서 넘기기만 한다 |
| `Infrastructure.*Account` / `*Chat` | infrastructure | 제공자별 `AccountKeeper IO` · `Agent IO` 구현 |
| `Infrastructure.Scope`, `Operation` | infrastructure | 자원 수명 범위(정리 동작 등록)와 제한 시간 |
| `Infrastructure.Process`, `Profile`, `Rpc` | infrastructure | 자식 프로세스 구동, 격리 프로필과 잠금, JSON-RPC 클라이언트 |
| `Protocol.SystemPromptFile` | protocol | `system-prompt.md` 바이트를 디코딩 · 검증한다(순수) |
| `Infrastructure.SystemPrompt` | infrastructure | 프로필의 `system-prompt.md`를 읽어 `Prompt.withStandingInstructions`로 싣는다 |
| `Protocol.HistoryLog` | protocol | 이력 항목 인코딩, UTC 시각 문자열(`time`의 ISO 8601 형식), 최근 항목 추리기(순수) |
| `Infrastructure.History` | infrastructure | 프로필의 `history.jsonl`에 질문을 덧붙이고 끝부분을 읽는다 |
| `Protocol.ExecutablePath` | protocol | `PATH`에서 실행 파일 후보 경로 계산(순수). `Infrastructure.Executable`이 실제 파일을 확인한다 |
| `Infrastructure.LineChannel`, `JsonConnection` | infrastructure | 자식 프로세스 출력의 줄 단위 채널, 그 위의 JSON 송수신 |
| `Infrastructure.RuntimeContext` | infrastructure | 프로필 · 실행 파일 · 작업 디렉터리 · 제한 시간을 묶은 실행 문맥 |
| `Protocol.WorkPath` | protocol | 요청한 작업 디렉터리의 경로 계산(순수): `~`와 상대 경로를 푼다 |
| `Infrastructure.WorkDirectory` | infrastructure | `Navigator IO` 구현: `Protocol.WorkPath`가 계산한 경로를 정규화하고 실제로 있는 디렉터리인지 확인한다 |
| `Infrastructure.Shell` | infrastructure | `!명령`을 `/bin/sh -c`로 실행해 출력 줄을 넘겨주고 종료 상태를 돌려준다. `/shell`용으로 사용자의 셸을 터미널에 직접 붙여 실행한다 |
| `Infrastructure.Parallel` | infrastructure | 스파크 기반 순수 병렬 `map`, 큰 JSON 줄(64 KiB 이상)의 별도 스레드 디코딩 |
| `Reasoning.ProjectCheck` | reasoning | 프로젝트 검사 명령과 판정(종료 상태 → `Passed`·`Broken`·`Overran`), 에이전트에게 보낼 실패 보고 |
| `Reasoning.Repair` | reasoning | 자동 수리의 상태 머신(`Resting` ⇄ `Mending{attempt}`), 시도 횟수 값 객체, 수리 요청문 |
| `Kernel.ToolActivity` | kernel | 도구 활동, 그 대상(`subject`: 실행한 명령이나 파일), 셸 명령이면 명령 전문(`command`)과 결과로 받은 출력(`output`), 파일에 미치는 영향(`Inspects` · `Edits [경로]` · `Unclear`) |
| `Reasoning.PropertyTest` | reasoning | 속성 테스트의 실행 방법·프로그램 값 객체, 요청문, 판정(`Unrefuted`·`Countered`·`Untested`) |
| `Application.Contexts.TestProperty` | application | 테스트 초안 → 승인 → `Prober m` 역할로 실행 → 판정 이벤트 |
| `Infrastructure.PropertyTest` | infrastructure | `Prober IO` 구현: 파일을 배타적으로 만들어 실행하고 지운다 |
| `Application.Contexts.CheckProject` | application | 검사 명령을 `Checker m` 역할로 실행하고 판정을 이벤트로 낸다 |
| `Infrastructure.ProjectCheck` | infrastructure | `Checker IO` 구현: 명령을 작업 디렉터리에서 실행하고 출력 끝부분, 종료 상태, 걸린 시간을 모은다 |
| `Presentation.App` | presentation | `update :: Model -> Message -> (Model, [Action])`. 메시지를 아래 모듈로 나눠 보내는 진입점이고, 바깥에서는 이 모듈만 쓴다 |
| `Presentation.Model` | presentation | UI 상태 머신의 타입(`Model`·`Message`·`Action`·`Phase`·`Dialog`)과 기본 연산(알림 추가, 작업 시작) |
| `Presentation.Composer` | presentation | 입력 줄 상태(편집기 · 이력 · 이력 위치 · 마지막으로 지운 텍스트)와 그 전이 |
| `Presentation.Inspection` | presentation | 검사 · 수리 상태(검사 명령, 이번 턴에 고친 파일, 검사 빚, 보고, 수리 루프)와 그 전이 |
| `Presentation.Input` | presentation | 키·붙여넣기·휠 → 편집, 이력, 스크롤, 제출 |
| `Presentation.Execute` | presentation | 명령 실행: 세션·제공자·권한 설정, 메시지 전송, 작업 디렉터리 변경 |
| `Presentation.Dialog` | presentation | 승인·질문 대화상자: 열기, 응답, 스크롤, 화면에 보일 줄 계산 |
| `Presentation.PathCompletion` | presentation | `/cd` 경로 완성의 판단(순수): 후보 없음 · 하나로 채움 · 공통 부분까지 좁힘 |
| `Presentation.Pane` | presentation | 명령 실행 기록 Pane(순수): 실행(`Run`: 누가 · 명령 · 출력 · 상태) 목록, 제어 문자열 제거, 스크롤, 화면 분할 방식(`Whole` · `Side` · `Below`), 실패 보고문 |
| `Presentation.Ansi` | presentation | 출력 한 줄의 색 지정(SGR)을 해석해 색 조각으로 나눈다(순수). 줄을 넘어 이어지는 색 상태를 `Paint`로 들고 다닌다 |
| `Presentation.ShellSyntax` | presentation | 명령줄의 낱말 구분과, 색이 없는 출력 줄에 대한 강조 규칙(순수) |
| `Presentation.Console` | presentation | `!명령` · `/pane` · `/shell`의 전이: Pane 열기, 출력 반영, 종료 결과 알림과 실패 보고 전달, 에이전트가 실행한 명령의 기록 |
| `Presentation.Checks` | presentation | 검증·프로젝트 검사·속성 테스트·자동 수리의 설정과 결과 반영 |
| `Presentation.View`, `Layout`, `Transcript` | presentation | 화면 렌더링, 줄바꿈 캐시 |
| `Presentation.Markdown` | presentation | 어시스턴트 답변의 Markdown 구문 강조(줄 단위, 코드 블록 상태를 줄 사이로 전달) |
| `Presentation.Org` | presentation | 어시스턴트 답변의 Org-mode 구문 강조(같은 줄 단위 인터페이스) |
| `Presentation.Highlight`, `Syntax` | presentation | 두 강조기가 함께 쓰는 스타일 · 구간 타입, 답변 형식에 따른 강조기 선택 |
| `Presentation.Command` | presentation | 슬래시 명령 파싱과 도움말 |
| `Presentation.Editor`, `Approval` | presentation | 입력 줄 편집기, 승인 · 질문 대화상자의 문구와 응답 해석 |

## 주요 의존성

| 패키지 | 용도 |
| --- | --- |
| `aeson` | JSON 인코딩 · 디코딩 |
| `vty`, `vty-crossplatform` | 터미널 이미지와 키 타입(순수), 터미널 입출력(`main` 전용) |
| `async`, `stm` | 스레드, 취소, 경계 있는 큐 |
| `process`, `unix` | 자식 프로세스와 프로세스 그룹, 파일 잠금, 신호 |
| `parallel`, `deepseq` | 스파크 기반 병렬 `map`, 디코딩 결과 완전 평가 |
| `text`, `bytestring`, `containers`, `transformers`, `directory`, `filepath` | 기본 자료형과 유틸리티 |
| `time` | 이력의 UTC 시각 문자열, 테스트 |
| `tasty`, `tasty-hunit`, `tasty-quickcheck` | 테스트 |
| `fourmolu`, `hlint` | 포맷, 린트 (별도 설치) |

## 테스트

```bash
make test
```

| 대상 | 방식 |
| --- | --- |
| kernel · identity · chat | 단위 테스트. 상태 머신은 신호 열을 접어 결과를 비교한다 |
| protocol | 녹화한 JSONL 픽스처(`packages/protocol/test/fixtures/`)로 프로세스 없이 코덱과 턴 상태 머신을 검증한다 |
| application | 가짜 역할 구현으로 컨텍스트를 검증한다 |
| infrastructure | 시나리오를 재생하는 가짜 런타임 실행 파일(`packages/infrastructure/fake/Main.hs`)로 통합 테스트한다 |
| presentation | 명령 파싱, 편집기, `App.update`, `View.render` 순수 테스트. 줄바꿈 캐시는 QuickCheck 2,000건으로 검증한다 |
| architecture | 워크스페이스 구성, 의존성 방향, 순수성, export 목록, 주석 금지(`{-@ @-}` 명세 제외) 규칙 검사 |

실제 계정을 쓰는 확인은 `make run`으로 TUI를 열어 `/login`과 메시지 전송을 직접 해 본다.

## 라이선스

BSD-3-Clause. [LICENSE](LICENSE)를 참고한다.
