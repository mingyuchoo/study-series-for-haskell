#!/usr/bin/env bash
# 의존성 확인부터 포맷, 린트, 빌드, 테스트, 실행까지 한 번에 처리합니다.
set -euo pipefail

GHC_VERSION="9.10.3"
ELM_VERSION="0.19.3"
PROTO_LENS_PROTOC_VERSION="0.9.0.1"
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'EOF'
사용법: ./scripts/run.sh [단계] [옵션]

단계 (생략하면 all):
  all          generate를 뺀 아래 단계를 순서대로 모두 실행
  deps         도구 확인, Haskell과 npm 패키지 설치
  generate     proto에서 backend/gen을 다시 생성 (.proto를 고쳤을 때만)
  format       코드 포맷 (fourmolu, elm-format)
  lint         린트와 계층 검사 (hlint, 순수 Elm 코드의 단독 컴파일)
  build        서버, 클라이언트, 프론트엔드 빌드
  test         백엔드와 프론트엔드 테스트
  e2e          화면 없는 Chrome으로 HTTP/3 종단 간 테스트
  start        빌드 후 서버와 개발 서버 실행 (Ctrl+C로 종료)

옵션:
  --h3         개발 서버 대신 HTTP/3로 접속하는 전용 Chrome을 엶
  --check      파일을 고치지 않고 포맷이 맞는지만 검사
  --skip-run   all에서 마지막 실행 단계를 생략
  -h, --help   도움말

CI에서는 ./scripts/run.sh --check --skip-run 을 사용하세요.
EOF
}

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31m오류:\033[0m %s\n' "$*" >&2; exit 1; }
in_backend() { (cd "$ROOT/backend" && "$@"); }
in_frontend() { (cd "$ROOT/frontend" && "$@"); }

STAGE=""
CHECK=0
SKIP_RUN=0
H3=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    all | deps | generate | format | lint | build | test | e2e | start)
      [[ -z "$STAGE" ]] || die "단계는 하나만 지정할 수 있습니다: $STAGE, $1"
      STAGE="$1"
      ;;
    --check) CHECK=1 ;;
    --skip-run) SKIP_RUN=1 ;;
    --h3) H3=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "알 수 없는 인자: $1" ;;
  esac
  shift
done

# ---------------------------------------------------------------- 의존성

require() { # 명령 설치안내
  command -v "$1" >/dev/null 2>&1 || die "$1 이(가) 필요합니다. $2"
}

ensure_tools() {
  require "ghc-$GHC_VERSION" "ghcup install ghc $GHC_VERSION 으로 설치하세요."
  require cabal "ghcup install cabal 로 설치하세요."
  require elm "https://guide.elm-lang.org/install/elm.html 에서 $ELM_VERSION 을 설치하세요."
  require npm "https://nodejs.org 에서 Node.js LTS를 설치하세요."
  [[ "$(elm --version)" == "$ELM_VERSION" ]] || die "elm $ELM_VERSION 이 필요합니다 (현재 $(elm --version))."
}

ensure_npm_packages() {
  local installed="$ROOT/frontend/node_modules/.package-lock.json"
  if [[ ! -f "$installed" || "$ROOT/frontend/package.json" -nt "$installed" ]]; then
    step "npm 패키지 설치"
    in_frontend npm install --no-audit --no-fund
    touch "$installed"
  fi
}

npm_tool() { "$ROOT/frontend/node_modules/.bin/$1" "${@:2}"; }

ensure_certs() {
  require openssl "패키지 관리자로 설치하세요."
  if [[ ! -f "$ROOT/certs/server.crt" || ! -f "$ROOT/certs/alice.crt" ]]; then
    step "개발용 인증서 생성"
    "$ROOT/scripts/gen-certs.sh"
  fi
  local name
  for name in ca server alice; do
    openssl x509 -in "$ROOT/certs/$name.crt" -noout -checkend 3600 >/dev/null ||
      die "certs/$name.crt 가 만료되었습니다. certs 폴더를 지우고 다시 실행하세요."
  done
}

# ---------------------------------------------------------------- 단계

run_deps() {
  step "도구 확인"
  ensure_tools
  printf 'ghc %s, %s, elm %s, node %s\n' "$GHC_VERSION" "$(cabal --version | head -1)" "$(elm --version)" "$(node --version)"
  ensure_npm_packages
  step "Haskell 패키지 설치 (처음에는 몇 분 걸립니다)"
  # 패키지 목록이 없거나 cabal.project.freeze보다 오래되었으면 갱신한 뒤 다시 시도합니다.
  in_backend cabal build all --only-dependencies || { cabal update && in_backend cabal build all --only-dependencies; }
}

run_generate() {
  ensure_npm_packages
  step "proto에서 Haskell 코드 생성"
  if [[ ! -x "$ROOT/.tools/bin/proto-lens-protoc" ]]; then
    (cd / && cabal install "proto-lens-protoc-$PROTO_LENS_PROTOC_VERSION" --with-compiler="ghc-$GHC_VERSION" \
      --installdir="$ROOT/.tools/bin" --install-method=copy --overwrite-policy=always)
  fi
  (cd "$ROOT" && PATH="$ROOT/.tools/bin:$PATH" npm_tool buf generate --template scripts/buf.gen.yaml)
}

run_format() {
  ensure_npm_packages
  require fourmolu "ghcup이나 cabal install fourmolu 로 설치하세요."
  if [[ $CHECK -eq 1 ]]; then
    step "포맷 검사"
    in_backend fourmolu --quiet --mode check pure effect client app test
    in_frontend npm_tool elm-format --validate effect pure/src tests >/dev/null || die "Elm 코드의 포맷이 다릅니다."
  else
    step "포맷"
    in_backend fourmolu --quiet --mode inplace pure effect client app test
    in_frontend npm_tool elm-format --yes effect pure/src tests >/dev/null
  fi
}

run_lint() {
  require hlint "ghcup이나 cabal install hlint 로 설치하세요."
  step "린트와 계층 검사"
  in_backend hlint pure effect client app test
  # pure/elm.json에는 elm/http와 elm/browser가 없어, 순수 코드가 이를 쓰면 여기서 컴파일되지 않습니다.
  # shellcheck disable=SC2046
  (cd "$ROOT/frontend/pure" && elm make $(find src -name '*.elm') --output=/dev/null)
  node "$ROOT/scripts/check-layers.mjs"
}

run_build() {
  step "빌드"
  in_backend cabal build taskboard:lib:taskboard taskboard:exes
  mkdir -p "$ROOT/frontend/dist"
  in_frontend elm make effect/Main.elm --optimize --output=dist/elm.js
  cp "$ROOT"/frontend/static/* "$ROOT/frontend/dist/"
}

run_test() {
  ensure_npm_packages
  step "테스트"
  in_backend cabal test --test-show-details=direct
  in_frontend npm_tool elm-test --compiler "$(command -v elm)"
}

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

SERVER_PID=""
WEB_PID=""
TEMP_DATA=""
stop_all() {
  trap - EXIT INT TERM
  [[ -z "$WEB_PID" ]] || kill -TERM "$WEB_PID" 2>/dev/null || true
  # 서버는 SIGINT를 받으면 연결을 정리하고 끝납니다.
  [[ -z "$SERVER_PID" ]] || kill -INT "$SERVER_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  [[ -z "$TEMP_DATA" ]] || rm -rf "$TEMP_DATA"
}

start_server() {
  ensure_certs
  local port="${HTTPS_ADDR:-127.0.0.1:8443}" mtls_port="${MTLS_ADDR:-127.0.0.1:8444}" used
  port="${port##*:}"
  mtls_port="${mtls_port##*:}"
  for used in "$port" "$mtls_port"; do
    ! port_open "$used" || die "포트 $used 를 다른 프로그램이 쓰고 있습니다. 종료하거나 HTTPS_ADDR, MTLS_ADDR로 다른 주소를 지정하세요."
  done
  trap stop_all EXIT
  trap 'exit 0' INT TERM

  local server
  server="$(in_backend cabal list-bin taskboard-server)"
  cd "$ROOT/backend"
  "$server" &
  SERVER_PID=$!
  local tries=0
  until port_open "$port" && port_open "$mtls_port"; do
    kill -0 "$SERVER_PID" 2>/dev/null || die "서버가 시작되지 못했습니다. 위 로그를 확인하세요."
    tries=$((tries + 1))
    [[ $tries -lt 50 ]] || die "서버가 10초 안에 포트 $port 를 열지 않았습니다."
    sleep 0.2
  done
}

# 쓰던 서버와 DB를 건드리지 않도록 다른 포트와 임시 DB를 씁니다.
run_e2e() (
  step "HTTP/3 종단 간 테스트 (Chrome)"
  TEMP_DATA="$(mktemp -d)"
  export HTTPS_ADDR=127.0.0.1:18443 MTLS_ADDR=127.0.0.1:18444 GRPC_ADDR=127.0.0.1:15051
  export DATABASE_PATH="$TEMP_DATA/e2e.sqlite" LOG_LEVEL=warn
  start_server
  node "$ROOT/scripts/e2e.mjs"
)

has_chrome() {
  [[ -n "${CHROME_PATH:-}" || -d "/Applications/Google Chrome.app" || -d "/Applications/Chromium.app" ]] ||
    command -v google-chrome google-chrome-stable chromium chromium-browser >/dev/null 2>&1
}

run_start() {
  step "실행"
  start_server
  if [[ $H3 -eq 1 ]]; then
    node "$ROOT/scripts/open-h3.mjs" &
  else
    node "$ROOT/scripts/dev.mjs" &
  fi
  WEB_PID=$!
  printf '\n종료하려면 Ctrl+C를 누르세요.\n'
  # macOS 기본 bash 3.2에는 wait -n이 없어 주기적으로 확인합니다.
  while kill -0 "$SERVER_PID" 2>/dev/null && kill -0 "$WEB_PID" 2>/dev/null; do
    sleep 1
  done
  if [[ $H3 -eq 1 ]] && kill -0 "$SERVER_PID" 2>/dev/null && wait "$WEB_PID"; then
    WEB_PID=""
    exit 0 # 사용자가 Chrome을 닫았습니다.
  fi
  die "서버 또는 화면이 예기치 않게 종료되었습니다."
}

case "${STAGE:-all}" in
  all)
    run_deps
    run_format
    run_lint
    run_build
    run_test
    if has_chrome; then run_e2e; else step "Chrome이 없어 HTTP/3 종단 간 테스트를 건너뜁니다"; fi
    if [[ $SKIP_RUN -eq 1 ]]; then
      step "실행한 단계를 모두 통과했습니다"
    else
      run_start
    fi
    ;;
  deps) run_deps ;;
  generate) run_generate ;;
  format) run_format ;;
  lint) run_lint ;;
  build) ensure_tools; run_build ;;
  test) run_test ;;
  e2e) ensure_tools; run_build; run_e2e ;;
  start) ensure_tools; run_build; run_start ;;
esac
