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
- 어시스턴트 답변의 **Markdown 렌더링**: 제목, 코드 블록·인라인 코드, 굵게·기울임·취소선(중첩 조합 포함), 목록·체크박스(내어쓰기), 인용(`│`), 링크(`라벨 ↗`, 중첩 대괄호·괄호 URL·참조 링크 지원, 클릭/`Enter`로 URL 복사), 구분선(`─`), GFM 표(유니코드 테두리·열 정렬·자동 줄바꿈)를 기호 없이 서식이 적용된 형태로 그린다. 모호한 표기(`2 * 3`, `snake_case`, 닫히지 않은 기호)는 일반 텍스트로 두고, 4 KiB를 넘는 한 줄은 기본색(코드 블록 안이면 코드 색) 한 가지로 그린다. `/raw` 명령으로 원문 구문 강조 보기와 렌더링 보기를 언제든 전환할 수 있다.
- **Org-mode 답변**: `/format org`로 바꾸면 런타임에 Org 문법으로 답하라는 지시를 붙이고, 답변을 Org 규칙(제목 `*`, `#+TITLE:`, `#+begin_src`/`#+begin_quote` 블록, `*굵게*` `/기울임/` `_밑줄_` `+취소선+` `=verbatim=` `~code~`, `[[대상][설명]]` 링크, 체크박스, `TODO`/`DONE`, Org 표 `| ... |`)으로 렌더링한다. 이미 받은 답변은 받을 때의 형식 그대로 둔다.
- 제공자별 **질문·세션 이력**: 에이전트에 보낸 질문은 `~/.haskell-agent/<provider>/history.jsonl`에, 완료된 턴의 세션 정보는 `sessions.jsonl`에 남기며 ↑/↓ 이력 불러오기와 `/sessions` 목록 조회에 쓴다(아래 [질문 이력](#질문-이력) 참고).
- 제공자별 **시스템 프롬프트**: `~/.haskell-agent/<provider>/system-prompt.md`가 있으면 매 턴 읽어 런타임에 넘긴다(아래 [시스템 프롬프트](#시스템-프롬프트) 참고).
- 시작하면 세 제공자의 로그인 상태를 동시에 확인한다. 프로필 디렉터리는 이때 처음 만들어지며, 여러 제공자가 같은 루트를 동시에 만들어도 안전하다.
- 자식 프로세스 환경에서 API 키 계열 변수(`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY` 등)를 제거해 구독 계정 경로만 쓴다.
- 모든 작업은 제한 시간 300초 안에서 실행되고, 취소·시간 초과·종료 시 런타임의 프로세스 그룹 전체를 정리한다.

## 요구 사항

- [GHCup](https://www.haskell.org/ghcup/)으로 설치한 GHC 9.10.3과 cabal 3.16.1.0 이상
- 포맷·린트용 `fourmolu`, `hlint` (스크립트와 `make format` · `make lint`가 쓴다. 없으면 스크립트가 `cabal install`로 설치한다)
- LiquidHaskell 검증용 SMT 솔버 `z3`가 `PATH`에 있어야 한다(`--skip-liquid`로 검증을 건너뛰면 필요 없다)
- 쓰려는 제공자의 공식 CLI가 `PATH`에 있어야 한다: `claude`, `codex`, `agy`
- 대화형 터미널(TTY). macOS · Linux · Windows를 대상으로 한다. 플랫폼별 코드는 `Infrastructure.Platform` 한 모듈에 모여 있고 POSIX판(`packages/infrastructure/posix`)과 Windows판(`packages/infrastructure/windows`) 중 하나가 빌드된다. Windows판은 아직 실제 Windows에서 빌드 · 실행해 보지 않았다(아래 [Windows](#windows) 참고).

## 설치 방법

```bash
make install
```

`cabal update`와 `cabal build all --only-dependencies --enable-tests`를 실행해 의존성을 빌드한다. 버전은 `cabal.project.freeze`에 고정돼 있다.

의존성 설치부터 포맷·린트·LiquidHaskell 검증·빌드·테스트·실행까지 한 번에 하려면 스크립트를 쓴다.

```bash
scripts/run.sh
```

```powershell
scripts\run.ps1
```

| `run.sh` | `run.ps1` | 동작 |
| --- | --- | --- |
| `--skip-install` | `-SkipInstall` | 패키지 색인 갱신, `fourmolu` · `hlint` 설치, 의존성 빌드를 건너뛴다 |
| `--skip-liquid` | `-SkipLiquid` | LiquidHaskell 검증을 건너뛴다(`z3`가 없어도 된다) |
| `--skip-run` | `-SkipRun` | 테스트까지만 하고 TUI를 열지 않는다 |

스크립트는 활성 GHC가 `HASKELL_AGENT_GHC`(기본 9.10.3)와 다르거나, 검증을 건너뛰지 않았는데 `z3`가 없으면 중단한다. `fourmolu` · `hlint`는 없으면 `cabal install`로 설치한다. 의존성은 테스트와 벤치마크용까지 빌드하고, 대화형 터미널이 아니면 TUI 실행 단계를 건너뛴다.

### LiquidHaskell 검증

`kernel` · `identity` · `chat` 라이브러리는 [LiquidHaskell](https://ucsd-progsys.github.io/liquidhaskell/) GHC 플러그인으로 검증한다. 검증은 곧 컴파일이라, 일반 빌드와 섞이지 않도록 따로 둔다.

- `haskell-agent.cabal`의 수동 플래그 `liquid`(기본 꺼짐)를 켜면 세 라이브러리에 `liquidhaskell` 의존성과 `-fplugin=LiquidHaskell`이 붙는다.
- `cabal.project.liquid`가 이 플래그를 켜고, 버전은 `cabal.project.liquid.freeze`에 따로 고정한다. 빌드 산출물은 `dist-newstyle/liquid`에 둔다.
- `make liquid` 또는 스크립트의 검증 단계가 `cabal build --project-file=cabal.project.liquid --builddir=dist-newstyle/liquid lib:kernel lib:identity lib:chat`를 실행한다. 처음에는 LiquidHaskell 자체를 빌드하느라 오래 걸린다.
- 명세는 소스의 `{-@ ... @-}` 주석으로 쓴다. 주석 금지 규칙(아키텍처 테스트)은 이 형태만 예외로 둔다.
- 지금 명세가 있는 곳은 `Identity.SignIn`(끝난 상태는 `step`으로 바뀌지 않고, `outcome`은 끝난 상태에서만 값을 낸다)과 `Chat.Prompt`(오류 문구에 적힌 바이트 상한)다. 나머지 모듈은 명세가 없어 검사할 제약이 없다.
- 전역성 검사는 끈다(`--no-totality`). 튜플 패턴 매칭에서 오탐을 내고, 패턴 누락은 GHC의 `-Wall -Werror`가 이미 막는다.
- 한 모듈 안에서 두 타입이 같은 이름의 필드를 다른 타입으로 가지면(`Chat.Turn`의 `sessionId`) 그 타입에 대한 명세를 쓸 수 없다.

### Windows

`scripts\run.ps1`은 `run.sh`와 같은 단계를 PowerShell 5.1 이상에서 실행한다. Windows판 `Infrastructure.Platform`은 `base` · `directory` · `process`만 써서 다음처럼 동작한다.

| 기능 | POSIX | Windows |
| --- | --- | --- |
| 프로필 잠금 | `fcntl` 쓰기 잠금 | `GHC.IO.Handle.Lock.hTryLock`(`LockFileEx`) |
| 프로필 · 이력 파일 권한 | `0700` · `0600`, 소유자 검사, `O_NOFOLLOW` | 사용자 프로필의 ACL 상속에 맡기고 심볼릭 링크만 거부한다 |
| 런타임 프로세스 정리 | 프로세스 그룹에 `SIGKILL` | 잡 객체(`use_process_jobs`) 종료 |
| 실행 파일 탐색 | `PATH`, 실행 권한 | `Path`(대소문자 무시), `PATHEXT` 확장자 |
| 종료 신호 | `SIGTERM` · `SIGHUP` 처리, `SIGPIPE` 무시 | 없음 |
| 브라우저 열기 | `xdg-open` · `open` | `rundll32 url.dll,FileProtocolHandler` |

Windows판 모듈은 Linux에서 소스 디렉터리를 바꿔 끼워 컴파일하고 `infrastructure-test`를 통과시키는 것까지만 확인했다. 실제 Windows에서의 빌드 · 테스트 · TUI 실행은 아직 확인하지 않았다.

## 실행 방법

```bash
make run
```

`haskell-agent`는 명령줄 인자를 받지 않는다(인자가 있으면 종료 코드 2). 표준 입출력이 TTY가 아니면 종료 코드 1로 끝난다. 실행하면 대체 화면에 전체 화면 TUI가 열리고, 실행한 현재 디렉터리가 에이전트의 작업 디렉터리가 된다.

### Make 타깃

| 타깃 | 동작 |
| --- | --- |
| `make all` | `clean` → `format` → `lint` → `build` → `test` |
| `make install` | 패키지 색인 갱신과 의존성 빌드 |
| `make build` | `cabal build all` |
| `make test` | `cabal test all --test-show-details=direct` |
| `make run` | TUI 실행 |
| `make format` | `fourmolu --mode inplace` |
| `make lint` | `hlint` |
| `make liquid` | `kernel` · `identity` · `chat`을 LiquidHaskell로 검증 |
| `make doc` | haddock 문서 생성 |
| `make coverage` | HPC 커버리지와 함께 테스트 |
| `make bench` | 줄바꿈 캐시·JSON 디코딩 등 성능 측정 |
| `make repl` | `cabal repl` |
| `make clean` | 빌드 산출물 삭제 |

### 릴리스 패키지

```bash
scripts/release.sh
```

`-O2`로 릴리스 바이너리를 빌드해 `dist/`에 `.tar.gz` 번들과 `SHA256SUMS`, 그리고 설치 파일을 만든다. `--target`으로 종류를 고른다: `auto`(기본), `macos`(.pkg), `deb`, `rpm`, `linux`(.deb + .rpm), `none`(번들만). `--version`으로 버전을 지정하고, 생략하면 `haskell-agent.cabal`의 버전을 쓴다.

## 사용법

일반 텍스트를 입력하고 Enter를 누르면 현재 제공자에게 메시지를 보낸다. `/`로 시작하는 줄은 명령이다.

| 묶음 | 명령 | 동작 |
| --- | --- | --- |
| Account | `/login` | 브라우저로 로그인 |
| | `/login device` | 디바이스 코드로 로그인 (Codex 전용) |
| | `/logout`, `/status` | 로그아웃, 로그인 상태 확인 |
| Provider and session | `/provider claude\|codex\|antigravity` | 제공자 전환 (새 세션 시작). `chatgpt`는 `codex`, `agy`는 `antigravity`의 별칭이다 |
| | `/new`, `/clear` | 새 세션 시작(화면·도구 패인 초기화), 현재 세션 유지한 채 화면·도구 패인 비우기 |
| | `/sessions`, `/history [검색어]`, `/resume ID` | 최근 세션 목록(Enter로 재개), 과거 질문 목록(Enter로 입력창 불러오기), 이전 세션 이어가기 |
| | `/format markdown\|org` | 답변 문법과 렌더링 방식 (새 세션 시작, 기본 `markdown`) |
| | `/raw` | 렌더링 보기와 원문 구문 강조 보기 전환 (작업 중에도 가능) |
| | `/tools` | 우측 도구 활동 패인 보이기/숨기기 전환 (작업 중에도 가능) |
| Model | `/models`, `/model [ID]` | 모델 목록, 모델 지정 (ID가 없으면 기본 모델) |
| Permissions | `/permission default\|acceptEdits\|plan\|auto\|dontAsk\|bypassPermissions` | Claude 전용: 도구 사용 승인 방식 (기본 `auto`) |
| | `/approval untrusted\|on-request\|never` | Codex 전용: 명령 실행 전 승인 시점 (기본 `on-request`) |
| | `/sandbox read-only\|workspace-write\|danger-full-access` | Codex 전용: 명령이 건드릴 수 있는 범위 (기본 `workspace-write`) |
| General | `/help`, `/quit` (`/exit`) | 도움말, 종료 |

키 (Emacs 스타일):

| 키 | 동작 |
| --- | --- |
| Enter | 전송 (답변 포커스에서는 입력 줄로 복귀) |
| `C-x o` / `Shift+Tab` / 마우스 클릭 | 입력 줄 ↔ 답변 영역 ↔ 우측 도구 패인 포커스 전환 (입력 줄에서 `Tab`으로도 답변 영역 진입) |
| `Tab` (답변·도구 포커스) | Org-mode 방식 접기·펼치기 (코드 블록·긴 답변·도구 상세 정보) |
| `C-x t` / `C-x 1` | 우측 도구 활동 패인 보이기·숨기기 토글 / 닫기 (도구 첫 호출 시 자동 열림, 상태 줄 클릭으로도 열기) |
| `C-x C-c` | 종료 |
| `C-g` | `C-x` 프리픽스·검색·영역 마크 취소 → 대화상자 취소 → 입력 줄 복귀 → 입력 지우기 |
| `C-c` | 대화상자 거절 → 작업 중이면 취소 → 입력이 있으면 지우기 → 아니면 종료 |
| `C-d` | 입력 줄에서 글자 삭제 (입력이 비어 있고 작업 중이 아니면 종료) |
| `M-v` / `C-v`, PgUp / PgDn, 마우스 휠 | 활성 패인 페이지 스크롤 (휠은 한 칸에 3줄) |
| `M-<` / `M->` | 활성 패인 맨 위 / 맨 아래로 이동 |
| `Shift+↑` / `Shift+↓` | 입력 포커스에서도 답변 영역 한 줄 스크롤 |
| `C-p` / `C-n`, `↑` / `↓`, `p` / `n`, `Space` / `b`, `<` / `>`, `q` | 답변·도구 포커스에서 줄 커서 이동·페이지·처음/끝 이동 및 입력 복귀 |
| `C-SPC` / `C-@`, `M-w`, `c`, `Enter` | 답변·도구 포커스에서 영역 마크 설정(`C-SPC`), 영역·줄·URL 복사(`M-w`), 코드 블록 복사(`c`), 링크 복사·이력 불러오기·세션 재개(`Enter`) |
| `C-r`, `M-p` / `M-n`, `C-p` / `C-n`, `↑` / `↓` | 입력 포커스에서 역방향 이력 검색(`C-r`, `C-r`/`C-s` 탐색) 및 이전 입력 불러오기 |
| `C-a` / `C-e`, `C-b` / `C-f`, `M-b` / `M-f`, `C-h` / `C-d`, `C-k` / `C-u` / `C-w` / `M-d`, `C-y`, `C-t` | Emacs 스타일 줄 이동·단어 이동·잘라내기(kill ring)·붙여넣기(yank)·글자 바꾸기 |

마우스 휠을 받으려고 마우스 보고 모드를 켜므로, 텍스트를 선택해 복사할 때는 수정 키를 누른 채 드래그한다(iTerm2 · Terminal.app은 Option, 그 밖의 터미널은 대개 Shift).

도구 승인 대화상자에서는 `y`로 허용, `n` · Enter · Esc로 거절한다. 대화상자가 뜬 직후 0.5초 동안은 미리 친 키를 받지 않는다. 요청 내용이 화면보다 길면 PgUp/PgDn이나 마우스 휠로 넘겨 보며, 끝까지 본 뒤에만 허용할 수 있다. 방향 제어·폭 0 문자는 `<U+202E>`처럼 표기된다. 에이전트가 질문을 하면 선택지 번호나 직접 쓴 답을 입력하고 Enter로 보내며, Esc로 취소한다. 붙여넣은 텍스트는 승인 대화상자에 영향을 주지 않고, 줄바꿈과 탭은 공백으로 바뀐다.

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

- `time`은 UTC, `session`은 보낼 때의 세션 ID(새 세션의 첫 질문은 `null`), `cwd`는 앱을 실행한 디렉터리다.
- 시작할 때와 `/provider`로 바꿀 때 그 제공자의 최근 1000개를 읽어 ↑/↓ 이력으로 쓴다. 연달아 같은 질문은 하나로 합치고, 파일 끝 4 MiB만 읽는다.
- 일반 텍스트 파일이므로 직접 읽거나 고쳐도 된다. 해석할 수 없는 줄은 건너뛴다. 파일은 자동으로 줄어들지 않으니 필요하면 직접 정리한다.
  ```bash
  jq -r '.text' ~/.haskell-agent/claude/history.jsonl | tail -20
  ```
- 질문에 붙여넣은 비밀번호나 토큰도 평문으로 남는다. `HASKELL_AGENT_HISTORY=off`로 실행하면 이력을 읽지도 쓰지도 않는다.

## 환경 변수

| 변수 | 기본값 | 용도 |
| --- | --- | --- |
| `HASKELL_AGENT_HOME` | `~/.haskell-agent` | 프로필 루트 (제공자별 `claude` / `codex` / `antigravity` 하위 디렉터리) |
| `HASKELL_AGENT_CLAUDE_EXECUTABLE` | `claude` | Claude 런타임 실행 파일 |
| `HASKELL_AGENT_CODEX_EXECUTABLE` | `codex` | Codex 런타임 실행 파일 |
| `HASKELL_AGENT_ANTIGRAVITY_EXECUTABLE` | `agy` | Antigravity 런타임 실행 파일 |
| `HASKELL_AGENT_PASS_ENV` | (없음) | 런타임에 추가로 넘길 환경 변수 이름(쉼표로 구분). 기본으로는 `PATH`·`HOME`·로캘·프록시 등 허용 목록만 넘긴다 |
| `HASKELL_AGENT_HISTORY` | (켜짐) | `off`이면 질문 이력을 읽지도 쓰지도 않는다 |
| `HASKELL_AGENT_DOMAINS` | `min 8 (프로세서 수 - 1)` | 병렬 작업의 워커 수 (`0`이면 순차 실행) |
| `HASKELL_AGENT_GHC` | `9.10.3` | `scripts/`가 요구하는 GHC 버전 |
| `HASKELL_AGENT_SIGN_IDENTITY` | (없음) | `scripts/release.sh`의 macOS 설치 파일 서명 ID |

## 프로젝트 구조

cabal 패키지 하나 안에 바운디드 컨텍스트별 · Clean Architecture 계층별 **내부 라이브러리**를 둔다.

```
.
├── haskell-agent.cabal          내부 라이브러리 7개, 실행 파일, 테스트, 벤치 선언
├── cabal.project                -Werror, 테스트 활성화
├── cabal.project.freeze         의존성 버전 고정
├── cabal.project.liquid         LiquidHaskell 검증용 프로젝트(+ .freeze)
├── Makefile
├── fourmolu.yaml · .hlint.yaml  포맷 · 린트 설정
├── docs/design.md               설계 문서
├── scripts/                     run.sh · run.ps1 · release.sh · common.sh(공용 함수)
├── bench/                       성능 측정 (make bench)
├── tests/architecture/          의존성 방향 · 순수성 · 주석 금지 규칙 검사
└── packages/
    ├── kernel/                  공유 커널: Provider, Error, Event, ToolActivity
    ├── identity/                "계정" 컨텍스트: AuthStatus, LoginPolicy, Model, SignIn
    ├── chat/                    "대화" 컨텍스트: Prompt, Interaction, Conversation, Turn, 권한 정책
    ├── protocol/                순수 와이어 코덱 + 제공자별 턴 상태 머신
    ├── application/             DCI 역할(Roles/)과 컨텍스트(Contexts/), Operation
    ├── infrastructure/          부수효과 어댑터: 프로세스, 프로필, RPC, 제공자별 계정 · 채팅
    │   └── fake/                테스트용 가짜 런타임 실행 파일
    ├── presentation/            순수 TUI (Elm 방식 model / update / view)
    └── main/app/                조합 루트. 유일한 공개 실행 파일 (Main.hs, Terminal.hs)
```

각 패키지는 `src/`(소스)와 `test/`(tasty)를 가진다.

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
- `kernel` · `identity` · `chat` · `protocol` · `application` · `presentation`은 순수하다. 소스에 `IO` · `IORef` · `MVar` · `STM` · `unsafePerformIO`가 나오지 않고, `async` · `stm` · `process` · `unix` 같은 패키지에 의존하지 않는다.
- 부수효과는 `infrastructure`와 `main`에만 있다.
- 이 규칙은 [tests/architecture/Main.hs](tests/architecture/Main.hs)가 `haskell-agent.cabal`과 소스를 스캔해 강제한다.
- 소스에는 LiquidHaskell 명세(`{-@ ... @-}`) 말고는 주석을 쓰지 않고(아키텍처 테스트가 검사한다), 모든 모듈은 export 목록으로 공개 표면을 제한한다(`-Wmissing-export-lists` + `-Werror`).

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
| `Application.Roles.*` | application | `AccountKeeper m`, `Agent m`, `Operator m`, `Authorizer m` 역할 레코드 |
| `Application.Contexts.*` | application | 유스케이스: `SignIn.run`, `ManageAccount.{status,logout,models}`, `TakeTurn.run` |
| `Application.Operation` | application | 작업 수명주기 (`Idle` → `Running` ⇄ `Asking`) |
| `Infrastructure.*Account` / `*Chat` | infrastructure | 제공자별 `AccountKeeper IO` · `Agent IO` 구현 |
| `Infrastructure.Scope`, `Operation` | infrastructure | 자원 수명 범위(정리 동작 등록)와 제한 시간 |
| `Infrastructure.Process`, `Profile`, `Rpc` | infrastructure | 자식 프로세스 구동, 격리 프로필과 잠금, JSON-RPC 클라이언트 |
| `Infrastructure.Platform` | infrastructure | 운영체제별 구현(파일 잠금, 비공개 파일, 프로세스 트리 종료, 신호). POSIX판과 Windows판 중 하나만 빌드된다 |
| `Infrastructure.SystemPrompt` | infrastructure | 프로필의 `system-prompt.md`를 읽고 검증해 `Prompt` 옵션에 싣는다 |
| `Infrastructure.History` | infrastructure | 프로필의 `history.jsonl`에 질문을 덧붙이고 최근 항목을 읽는다 |
| `Infrastructure.LineChannel`, `JsonConnection` | infrastructure | 자식 프로세스 출력의 줄 단위 채널, 그 위의 JSON 송수신 |
| `Infrastructure.RuntimeContext` | infrastructure | 프로필 · 실행 파일 · 작업 디렉터리 · 제한 시간을 묶은 실행 문맥 |
| `Infrastructure.Parallel` | infrastructure | 스파크 기반 순수 병렬 `map`, 큰 JSON 줄(64 KiB 이상)의 별도 스레드 디코딩 |
| `Presentation.App` | presentation | `update :: Model -> Message -> (Model, [Action])` |
| `Presentation.View`, `Layout`, `Transcript` | presentation | 화면 렌더링, 줄바꿈 캐시 |
| `Presentation.Markdown` | presentation | 어시스턴트 답변의 Markdown 렌더링·구문 강조(코드 블록·표 상태를 줄 사이로 전달) |
| `Presentation.Org` | presentation | 어시스턴트 답변의 Org-mode 렌더링·구문 강조(같은 상태 머신 인터페이스, Org 표 포함) |
| `Presentation.Highlight`, `Syntax`, `Table`, `Wrap` | presentation | 스타일·블록·모드(`Rendered`/`Raw`) 타입, 유니코드 테두리 표 레이아웃, UTF-8 폭·줄바꿈 |
| `Presentation.Command` | presentation | 슬래시 명령 파싱과 도움말 |
| `Presentation.Editor`, `Approval` | presentation | 입력 줄 편집기, 승인 · 질문 대화상자의 문구와 응답 해석 |

## 주요 의존성

| 패키지 | 용도 |
| --- | --- |
| `aeson` | JSON 인코딩 · 디코딩 |
| `vty`, `vty-crossplatform` | 터미널 이미지와 키 타입(순수), 터미널 입출력(`main` 전용) |
| `async`, `stm` | 스레드, 취소, 경계 있는 큐 |
| `process`, `unix` | 자식 프로세스와 프로세스 그룹, 파일 잠금, 신호 (`unix`는 Windows가 아닐 때만) |
| `liquidhaskell` | `kernel` · `identity` · `chat` 검증 (`liquid` 플래그를 켰을 때만) |
| `parallel`, `deepseq` | 스파크 기반 병렬 `map`, 디코딩 결과 완전 평가 |
| `text`, `bytestring`, `containers`, `transformers`, `directory`, `filepath` | 기본 자료형과 유틸리티 |
| `time` | 이력 항목의 시각 |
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
| architecture | 의존성 방향, 순수성, export 목록, 주석 금지 규칙 검사 |

실제 계정을 쓰는 확인은 `make run`으로 TUI를 열어 `/login`과 메시지 전송을 직접 해 본다.

## 라이선스

BSD-3-Clause. [LICENSE](LICENSE)를 참고한다.
