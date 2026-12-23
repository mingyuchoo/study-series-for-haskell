# Taskboard: gRPC-Web + mTLS, gRPC, HTTP/3, QUIC 예제 (Haskell + Elm)

하나의 gRPC 서비스를 여러 전송 방식으로 제공하는 작은 작업 보드입니다. 한쪽에서 바꾼 내용은 전송 방식과 관계없이 모든 화면에 실시간으로 반영됩니다. [`rust-grpc-quic`](../rust-grpc-quic)을 백엔드는 Haskell(GHC 9.10.3), 프론트엔드는 Elm 0.19.3으로 옮긴 것이며, 같은 `.proto`를 쓰므로 원본 Rust 클라이언트로도 접속할 수 있습니다.

```
브라우저 (Elm)
  1. 로그인  ── mTLS / HTTP/2 / TCP :8444 ─────────▶ tls + http2 ─ 세션 쿠키 발급
  2. 통신    ── gRPC-Web / HTTP/3 / QUIC / UDP :8443 ▶ quic + http3 ┐
     (대체)  ── gRPC-Web / HTTP/2 / TCP :8443 ──────▶ tls + http2 ──┤
Haskell 클라이언트                                                  ├▶ Handler ▶ 유스케이스 ▶ SQLite
     ── gRPC + mTLS / HTTP/3 / QUIC / UDP :8443 ────▶ quic + http3 ─┤
     ── gRPC + mTLS / HTTP/2 / TCP :50051 ──────────▶ tls + http2 ──┘
```

서버는 인증서의 CN을 호출자 이름으로 사용합니다.

## 원본과 다른 점

| | Rust + React | Haskell + Elm |
|---|---|---|
| 상태 전이의 보증 | Verus로 **증명** | QuickCheck로 **시험**. 속성마다 경계값을 섞은 입력 2,000개를 확인하지만 증명은 아닙니다 |
| TCP의 HTTP 버전 | HTTP/1.1, HTTP/2 | **HTTP/2만**. HTTP/1.1로 오면 505로 거절합니다 |
| 서버 구성 | Actix Web, tonic, h3 | 처리기 하나를 HTTP/2와 HTTP/3가 함께 씁니다 |
| 프론트엔드의 protobuf | 생성 코드 | 손으로 쓴 작은 코덱 (아래 참고) |
| 로그 설정 | `RUST_LOG` | `LOG_LEVEL` (`debug`, `info`, `warn`, `error`) |
| Windows | `run.ps1` (미검증) | 없음 |

## 브라우저와 HTTP/3

브라우저는 QUIC에서 클라이언트 인증서를 내지 못합니다. 그래서 mTLS는 로그인에만 쓰고, 이후 통신은 세션 쿠키로 인증합니다.

- 화면은 세션이 없거나 만료되면 `/login`을 조용히 호출합니다. 이 요청은 mTLS 포트로 이동하고, 브라우저가 인증서를 내면 서버가 쿠키를 설정합니다. 실패하면 로그인 버튼을 보여 줍니다.
- 로그인 포트는 HTTP/3를 광고하지 않습니다. 브라우저가 항상 TCP로 접속하므로 인증서를 낼 수 있습니다.

**평소 쓰는 브라우저는 로컬에서 HTTP/2로 접속합니다.** Chrome은 사설 CA가 발급한 인증서로는 QUIC을 쓰지 않습니다. 로컬에서 HTTP/3를 보려면 아래의 `--h3`를 사용하세요. 공인 인증서를 쓰는 실제 도메인에서는 시험하지 않았습니다.

### 쿠키로 바꾸며 달라진 보안

mTLS는 연결마다 개인 키를 가졌는지 증명하지만, 쿠키는 훔친 사람도 쓸 수 있습니다. 위험을 줄이기 위해 다음과 같이 합니다.

- 쿠키는 `__Host-` 접두사와 `HttpOnly`, `Secure`, `SameSite=Strict`를 쓰고 15분 뒤 만료됩니다.
- 서버는 토큰의 SHA-256 해시만 저장합니다.
- 로그아웃하면 그 사용자의 모든 세션이 무효가 되고, 열려 있던 Watch 스트림도 몇 초 안에 끊깁니다.

쿠키는 포트를 구분하지 않으므로, 같은 PC의 `localhost`에서 도는 다른 HTTPS 서버에도 전송됩니다. 모든 요청에 mTLS가 필요하면 <https://localhost:8444>를 그대로 쓰세요. 같은 화면이 쿠키 없이 동작합니다.

## 실행

[ghcup](https://www.haskell.org/ghcup/)으로 설치한 GHC 9.10.3과 cabal, [Elm 0.19.3](https://guide.elm-lang.org/install/elm.html), Node.js, OpenSSL이 필요합니다. 포맷과 린트에는 fourmolu와 hlint도 씁니다. 나머지(Haskell과 npm 패키지, 개발용 인증서)는 스크립트가 준비합니다. Node.js는 개발 도구일 뿐, 서버와 화면에는 들어가지 않습니다.

```bash
./scripts/run.sh
```

의존성 설치, 포맷, 린트, 빌드, 테스트, HTTP/3 종단 간 테스트를 차례로 거친 뒤 서버와 개발 서버를 띄웁니다. 한 단계라도 실패하면 멈춥니다. 한 단계만 실행할 수도 있습니다.

| 명령 | 하는 일 |
|---|---|
| `run.sh start` | 검사 없이 빌드하고 실행 |
| `run.sh start --h3` | HTTP/3로 접속하는 전용 Chrome과 함께 실행 |
| `run.sh e2e` | 화면 없는 Chrome으로 HTTP/3 종단 간 테스트 |
| `run.sh generate` | `.proto`를 고친 뒤 `backend/gen`을 다시 생성 |
| `run.sh lint`, `run.sh test` 등 | 해당 단계만 (`run.sh --help` 참고) |
| `run.sh --check --skip-run` | CI용. 파일을 고치지 않고 검사하며 서버를 띄우지 않음 |

### 브라우저로 열기

**HTTP/3로 보기**: 전용 Chrome이 임시 프로필로 열립니다. 이 서버의 공개 키만 예외로 허용하고 `alice`로 로그인까지 해 주므로 인증서를 가져올 필요가 없습니다. 창을 닫으면 서버도 종료되고 프로필은 지워집니다.

```bash
./scripts/run.sh start --h3
```

**개발하기**: `--h3` 없이 실행하고 <http://localhost:5173>을 엽니다. Elm 코드를 고치면 다시 컴파일하고 새로고침합니다. 개발 서버가 `alice` 인증서로 mTLS를 대신하므로 HTTP/3와 로그인 화면은 거치지 않습니다.

**브라우저에서 직접 로그인**: `certs/ca.crt`를 신뢰할 인증 기관으로, `certs/alice.p12`(암호 `changeit`)를 개인 인증서로 가져온 뒤 <https://localhost:8443>을 엽니다. 실습이 끝나면 두 인증서를 모두 제거하세요. `certs/ca.key`를 가진 사람은 이 CA를 신뢰하는 브라우저를 속일 수 있습니다.

### HTTP/3와 HTTP/2 클라이언트

서버를 띄운 채 `backend`에서 실행합니다. 기본은 HTTP/3입니다.

```bash
cabal run -v0 taskboard-client -- watch
```

```bash
cabal run -v0 taskboard-client -- add "QUIC로 추가"
```

```bash
cabal run -v0 taskboard-client -- --transport h2 whoami
```

## 구조

Clean Architecture의 계층과 별개로, 최상위 폴더가 순수 코드(`pure`)와 부작용 코드(`effect`)를 나눕니다.

| 역할 | 백엔드 (`backend/`) | 프론트엔드 (`frontend/`) |
|---|---|---|
| 상태 전이 | `pure/Taskboard/Kernel.hs` | |
| 도메인 규칙 | `pure/Taskboard/Domain` | `pure/src/Domain` |
| 화면 상태 결정 | | `pure/src/Application` (`update` 함수) |
| 표현 변환 | `pure/Taskboard/Interface` | `pure/src/Interface`, `pure/src/Presentation` |
| 포트(부작용의 계약) | `effect/Taskboard/Application/Ports.hs` | `effect/Ports.elm` |
| 부작용 조율 | `effect/Taskboard/Application` | `effect/Main.elm` |
| 구현 | `effect/Taskboard/{Infrastructure,Server}` | `effect/TaskApi.elm`, `static/main.js` |
| 조립 | `effect/Taskboard/Server.hs` | `effect/Main.elm` |

- **백엔드**: 유스케이스는 "읽기 → 순수 결정 → 쓰기 → 이벤트 발행" 순서입니다. 도메인은 현재 시각과 새 ID를 인자로 받습니다.
- **프론트엔드**: `update`가 다음 상태와 할 일 목록(`Command`)을 값으로 돌려주고, `Main.elm`만 그것을 `Cmd`로 바꿉니다.

경계는 다음 방법으로 지킵니다.

- **백엔드**: `taskboard:pure`는 별도 라이브러리이고 네트워크, DB, 동시성 패키지에 의존하지 않습니다. `base`의 `IO`까지 막지는 못하므로 리뷰에서 확인해야 합니다.
- **프론트엔드**: `pure/elm.json`에는 `elm/browser`가 없고 `elm/http`는 간접 의존뿐이라, 순수 코드가 이를 import하면 `run.sh lint`에서 컴파일되지 않습니다. 계층 방향은 `scripts/check-layers.mjs`가 검사합니다.

### Elm에서 손으로 쓴 부분

- **protobuf 코덱** (`Interface/TaskCodec.elm`): 공개된 Elm 생성기가 이 프로젝트의 buf와 맞지 않아 화면이 쓰는 메시지만 직접 옮겼습니다. `.proto`를 고치면 이 파일도 고쳐야 합니다. `buf convert`로 만든 바이트(`tests/Golden.elm`)를 Haskell과 Elm 테스트가 각각 확인하지만, 새 필드는 그 파일에도 추가해야 검사됩니다.
- **Watch 스트림** (`static/main.js`): `elm/http`는 응답이 끝나야 본문을 주므로 끝나지 않는 스트림에 쓸 수 없습니다. `fetch`로 받은 바이트를 포트로 넘기고, 해석은 Elm이 합니다.

## 설계 메모

- **처리기 하나**: `http2`와 `http3`가 같은 요청/응답 타입을 써서 `Server/Handler.hs` 하나로 네 리스너를 모두 처리합니다. `warp`는 `http3`와 `http2` 버전 요구가 충돌해 쓰지 않았습니다.
- **실시간 목록**: `WatchTasks`는 스냅샷을 먼저 보내고 변경 사항을 이어 보냅니다. 보내는 동안 밀린 변경은 한 번에 묶어 보냅니다. 받는 쪽이 너무 느려 이벤트를 놓치면 스트림을 끝내고, 프론트엔드가 다시 구독해 스냅샷부터 받습니다.
- **읽기와 쓰기의 분리**: SQLite 쓰기는 연결 하나를 가진 스레드가 맡고, 읽기는 별도 연결 4개를 씁니다. WAL 모드이므로 세션 확인이나 목록 조회가 다른 요청의 디스크 기록(fsync)을 기다리지 않습니다.
- **묶음 커밋**: 앞선 커밋이 디스크에 기록되는 동안 쌓인 쓰기는 트랜잭션 하나로 묶어 fsync를 나눠 씁니다. 응답은 자기 쓰기가 확정된 뒤에 나가므로 내구성은 그대로입니다. 이벤트는 커밋한 뒤 저장한 순서대로 발행합니다.
- **화면 파일의 캐시**: 파일마다 내용의 해시를 `ETag`로 보냅니다. 브라우저는 매번 확인하되, 바뀌지 않았으면 본문 없이 `304`만 받습니다.
- **동시 수정**: 상태 변경에 마지막으로 본 버전을 함께 보내며, 다르면 `ABORTED`로 거절합니다.
- **권한**: CA가 서명한 클라이언트 인증서로 로그인하면 누구나 모든 작업을 바꿀 수 있습니다. 인증서 폐기 목록(CRL)은 다루지 않습니다.
- **단일 프로세스**: 이벤트는 프로세스 안에서만 전달됩니다.

## 설정

서버 환경 변수입니다. 상대 경로는 실행 위치(`backend`) 기준입니다.

| 변수 | 기본값 |
|---|---|
| `HTTPS_ADDR` | `127.0.0.1:8443` (TCP와 UDP) |
| `MTLS_ADDR` | `127.0.0.1:8444` (로그인, 클라이언트 인증서 필수) |
| `PUBLIC_HOST` | `localhost` (로그인 이동에 쓰는 호스트) |
| `GRPC_ADDR` | `127.0.0.1:50051` |
| `ADVERTISE_HTTP3` | `true` |
| `CERT_DIR` | `../certs` |
| `DATABASE_PATH` | `../data/taskboard.sqlite` |
| `ASSETS_DIR` | `../frontend/dist` |
| `LOG_LEVEL` | `info` |

## 테스트

```bash
./scripts/run.sh test
```

`backend/test/TransportSpec.hs`는 임시 인증서로 실제 TCP와 UDP 소켓을 열어 모든 전송 방식, 로그인과 로그아웃, 전송 간 실시간 반영, 신뢰할 수 없는 인증서의 거절을 확인합니다. `scripts/e2e.mjs`는 실제 Chrome이 HTTP/3로 접속해 추가, 이동, 삭제, 로그아웃하는 과정을 확인합니다. 브라우저의 인증서 선택 창은 자동화하지 않으며, 테스트에서는 스크립트가 대신 로그인합니다.
