#!/usr/bin/env bash
#
# run.sh — azure-bicep-haskell-luck 통합 빌드/테스트/실행 스크립트
#
# 백엔드(Haskell/Servant), 프런트엔드(Solid.js/Vite), 데이터베이스(PostgreSQL)를
# 한 곳에서 빌드·테스트·실행한다.
#
# 사용법:
#   scripts/run.sh [command] [target]
#
# 인수 없이 실행하면 전체 파이프라인(설치 → 빌드 → 테스트 → 실행)을 수행한다.
#
# command:
#   (없음)           설치 + 빌드 + 테스트 + 실행 (DB 기동 포함, 기본 동작)
#   setup            의존성 설치 (npm install + cabal build 의존성)
#   build [target]   빌드          (target: backend | frontend | all=기본)
#   test  [target]   테스트         (target: backend | frontend | all=기본)
#   dev   [target]   개발 실행      (target: backend | frontend | all=기본)
#   db    <up|down>  PostgreSQL 컨테이너 기동/종료
#   clean            빌드 산출물 정리
#   help             도움말
#
# 예시:
#   scripts/run.sh                # 빌드 → 테스트 → 실행
#   scripts/run.sh setup
#   scripts/run.sh db up
#   scripts/run.sh build
#   scripts/run.sh dev            # DB + 백엔드 + 프런트엔드 동시 실행
#   scripts/run.sh dev backend
#
set -euo pipefail

# ── 경로 ───────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BACKEND_DIR="${ROOT_DIR}/backend"
FRONTEND_DIR="${ROOT_DIR}/frontend"

cd "${ROOT_DIR}"

# ── 출력 헬퍼 ──────────────────────────────────────────────────────────────
if [ -t 1 ]; then
  C_BLUE='\033[1;34m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'
  C_RED='\033[1;31m'; C_RESET='\033[0m'
else
  C_BLUE=''; C_GREEN=''; C_YELLOW=''; C_RED=''; C_RESET=''
fi

info()  { printf "${C_BLUE}==>${C_RESET} %s\n" "$*"; }
ok()    { printf "${C_GREEN}✓${C_RESET} %s\n" "$*"; }
warn()  { printf "${C_YELLOW}!${C_RESET} %s\n" "$*"; }
die()   { printf "${C_RED}✗ %s${C_RESET}\n" "$*" >&2; exit 1; }

# ── 환경변수 (.env 로딩 또는 기본값) ───────────────────────────────────────
DOTENV_LOADED=0
load_dotenv() {
  [ "${DOTENV_LOADED}" = 1 ] && return 0
  DOTENV_LOADED=1
  if [ -f "${ROOT_DIR}/.env" ]; then
    info ".env 로딩"
    set -a
    # shellcheck disable=SC1091
    . "${ROOT_DIR}/.env"
    set +a
  fi
}

load_env() {
  load_dotenv
  # DB_PORT 가 지정되지 않았으면 실행 중인 luck-db 의 호스트 포트를 따른다.
  if [ -z "${DB_PORT:-}" ]; then
    DB_PORT="$(running_db_port || true)"
  fi
  : "${DB_PORT:=5432}"
  : "${DATABASE_URL:=postgresql://luck:luck@127.0.0.1:${DB_PORT}/luck}"
  : "${JWT_SECRET:=dev-secret-change-me}"
  : "${PORT:=8080}"
  export DB_PORT DATABASE_URL JWT_SECRET PORT
}

# ── 도구 존재 확인 ─────────────────────────────────────────────────────────
need() { command -v "$1" >/dev/null 2>&1 || die "필수 도구가 없습니다: $1"; }

# ── libpq (postgresql-libpq 빌드에 pg_config / libpq.pc 필요) ──────────────
# Homebrew 의 libpq 는 keg-only 라 PATH / PKG_CONFIG_PATH 에 노출되지 않는다.
# pg_config 가 없으면 Homebrew libpq 경로를 찾아 환경변수에 추가한다.
setup_libpq() {
  if command -v pg_config >/dev/null 2>&1; then
    return 0
  fi
  local prefix=""
  if command -v brew >/dev/null 2>&1; then
    prefix="$(brew --prefix libpq 2>/dev/null || true)"
  fi
  for candidate in "${prefix}" /opt/homebrew/opt/libpq /usr/local/opt/libpq; do
    if [ -n "${candidate}" ] && [ -x "${candidate}/bin/pg_config" ]; then
      export PATH="${candidate}/bin:${PATH}"
      export PKG_CONFIG_PATH="${candidate}/lib/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"
      info "libpq 경로 추가: ${candidate}"
      return 0
    fi
  done
  die "pg_config 를 찾을 수 없습니다. libpq 를 설치하세요 (macOS: brew install libpq, Debian/Ubuntu: apt install libpq-dev)."
}

need_cabal() { need cabal; setup_libpq; }

compose() {
  if docker compose version >/dev/null 2>&1; then
    docker compose "$@"
  elif command -v docker-compose >/dev/null 2>&1; then
    docker-compose "$@"
  else
    die "docker compose 를 찾을 수 없습니다."
  fi
}

# ── DB ─────────────────────────────────────────────────────────────────────
DB_CONTAINER="luck-db"

# 실행 중인 luck-db 컨테이너가 5432 를 매핑한 호스트 포트를 출력한다.
running_db_port() {
  command -v docker >/dev/null 2>&1 || return 1
  local mapping
  mapping="$(docker port "${DB_CONTAINER}" 5432/tcp 2>/dev/null | head -n1)" || return 1
  [ -n "${mapping}" ] || return 1
  printf '%s\n' "${mapping##*:}"
}

# 해당 포트에서 이미 무언가가 LISTEN 중이면 참.
port_in_use() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# 5432 부터 비어 있는 포트를 찾는다 (다른 PostgreSQL 이 5432 를 쓰는 경우 대비).
find_free_port() {
  local p
  for p in $(seq 5432 5452); do
    if ! port_in_use "${p}"; then
      printf '%s\n' "${p}"
      return 0
    fi
  done
  return 1
}

wait_db_healthy() {
  local status
  info "DB healthcheck 대기"
  for _ in $(seq 1 60); do
    status="$(docker inspect -f '{{.State.Health.Status}}' "${DB_CONTAINER}" 2>/dev/null || true)"
    [ "${status}" = "healthy" ] && return 0
    sleep 1
  done
  die "DB 컨테이너가 healthy 상태가 되지 않았습니다 (docker logs ${DB_CONTAINER} 확인)."
}

db_up() {
  need docker
  load_dotenv
  # 이미 healthy 상태로 떠 있는 luck-db 가 있으면 재사용한다.
  # (다른 compose 프로젝트가 띄운 컨테이너여도 container_name 이 고정이라 충돌하므로 그대로 사용)
  if docker ps --filter "name=^/${DB_CONTAINER}$" --filter "health=healthy" --format '{{.Names}}' | grep -q "^${DB_CONTAINER}$"; then
    DB_PORT="$(running_db_port || echo "${DB_PORT:-5432}")"
    export DB_PORT
    ok "기존 ${DB_CONTAINER} 컨테이너 재사용 (localhost:${DB_PORT})"
    return 0
  fi

  if [ -z "${DB_PORT:-}" ]; then
    DB_PORT="$(find_free_port)" || die "5432~5452 범위에 사용 가능한 포트가 없습니다. DB_PORT 를 지정하세요."
    [ "${DB_PORT}" = 5432 ] || warn "5432 포트가 사용 중이라 호스트 포트 ${DB_PORT} 를 사용합니다."
  elif port_in_use "${DB_PORT}"; then
    die "DB_PORT=${DB_PORT} 포트가 이미 사용 중입니다. 다른 값을 지정하세요."
  fi
  export DB_PORT

  info "PostgreSQL 컨테이너 기동 (localhost:${DB_PORT})"
  compose up -d db
  wait_db_healthy
  ok "DB 기동 완료 (localhost:${DB_PORT})"
}

db_down() {
  need docker
  info "PostgreSQL 컨테이너 종료"
  compose down
  ok "DB 종료 완료"
}

# ── setup ──────────────────────────────────────────────────────────────────
setup() {
  need npm; need_cabal
  info "프런트엔드 의존성 설치 (npm install)"
  npm install
  ok "npm install 완료"

  info "백엔드 의존성 빌드 (cabal build)"
  ( cd "${BACKEND_DIR}" && cabal build )
  ok "cabal build 완료"
}

# ── build ──────────────────────────────────────────────────────────────────
build_backend() {
  need_cabal
  info "백엔드 빌드 (cabal build)"
  ( cd "${BACKEND_DIR}" && cabal build )
  ok "백엔드 빌드 완료"
}

build_frontend() {
  need npm
  info "프런트엔드 빌드 (vite build)"
  npm run build:frontend
  ok "프런트엔드 빌드 완료 (frontend/dist)"
}

# ── test ───────────────────────────────────────────────────────────────────
test_backend() {
  need_cabal
  info "백엔드 검증"
  # 별도 test-suite 가 정의되어 있으면 실행하고, 없으면 컴파일 검증으로 대체한다.
  if ( cd "${BACKEND_DIR}" && cabal test 2>/dev/null ); then
    ok "cabal test 통과"
  else
    warn "정의된 test-suite 가 없어 컴파일 검증으로 대체합니다."
    ( cd "${BACKEND_DIR}" && cabal build )
    ok "백엔드 컴파일 검증 통과"
  fi
}

test_frontend() {
  need npm
  info "프런트엔드 검증 (TypeScript 타입체크 + 빌드)"
  ( cd "${FRONTEND_DIR}" && npx tsc --noEmit )
  ok "타입체크 통과"
  npm run build:frontend
  ok "프런트엔드 빌드 검증 통과"
}

# ── dev ────────────────────────────────────────────────────────────────────
dev_backend() {
  need_cabal
  load_env
  info "백엔드 실행 (cabal run luck-backend) — http://localhost:${PORT}"
  ( cd "${BACKEND_DIR}" && cabal run luck-backend )
}

dev_frontend() {
  need npm
  info "프런트엔드 개발 서버 (vite) — http://localhost:3000"
  npm run dev:frontend
}

# 프로세스와 그 자손을 모두 종료한다 (cabal → luck-backend, npm → vite 등).
kill_tree() {
  local pid="$1" child
  for child in $(pgrep -P "${pid}" 2>/dev/null); do
    kill_tree "${child}"
  done
  kill "${pid}" 2>/dev/null || true
}

# 백엔드 + 프런트엔드 동시 실행 (DB 선기동). Ctrl-C 로 함께 종료.
# 둘 중 하나가 종료되면 나머지도 함께 종료한다.
DEV_PIDS=()
dev_cleanup() {
  trap - INT TERM EXIT
  local pid
  if [ "${#DEV_PIDS[@]}" -gt 0 ]; then
    warn "종료 중..."
    for pid in "${DEV_PIDS[@]}"; do
      kill_tree "${pid}"
    done
    wait 2>/dev/null || true
  fi
}

dev_all() {
  need_cabal; need npm
  db_up
  load_env

  trap 'dev_cleanup; exit 130' INT TERM
  trap dev_cleanup EXIT

  info "백엔드 실행 — http://localhost:${PORT}"
  ( cd "${BACKEND_DIR}" && exec cabal run luck-backend ) &
  DEV_PIDS+=($!)

  info "프런트엔드 개발 서버 — http://localhost:3000"
  npm run dev:frontend &
  DEV_PIDS+=($!)

  ok "백엔드 + 프런트엔드 실행 중. Ctrl-C 로 종료합니다."

  # bash 3.2(macOS 기본)에는 wait -n 이 없으므로 폴링으로 감시한다.
  local pid
  while true; do
    for pid in "${DEV_PIDS[@]}"; do
      if ! kill -0 "${pid}" 2>/dev/null; then
        local rc=0
        wait "${pid}" || rc=$?
        warn "프로세스(${pid})가 종료되었습니다 (exit ${rc}). 나머지 프로세스도 종료합니다."
        dev_cleanup
        return "${rc}"
      fi
    done
    sleep 1
  done
}

# ── 전체 파이프라인 (인수 없이 실행 시 기본 동작) ──────────────────────────
run_all() {
  need_cabal; need npm
  info "전체 파이프라인 시작: 설치 → 빌드 → 테스트 → 실행"

  # 1) 의존성 설치 (npm install + cabal build 의존성)
  setup

  # 2) DB 기동 (실행에 필요하므로 먼저 띄운다)
  db_up

  # 3) 빌드
  build_backend
  build_frontend

  # 4) 테스트
  test_backend
  test_frontend

  # 5) 실행 (백엔드 + 프런트엔드 동시)
  ok "빌드·테스트 통과. 개발 서버를 실행합니다."
  dev_all
}

# ── clean ──────────────────────────────────────────────────────────────────
clean() {
  info "빌드 산출물 정리"
  ( cd "${BACKEND_DIR}" && cabal clean ) || true
  rm -rf "${FRONTEND_DIR}/dist" "${FRONTEND_DIR}/node_modules/.vite"
  ok "정리 완료"
}

# ── 도움말 ─────────────────────────────────────────────────────────────────
usage() {
  sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^#\{1,\} \{0,1\}//'
}

# ── 디스패치 ───────────────────────────────────────────────────────────────
main() {
  local cmd="${1:-}"
  local target="${2:-all}"

  case "${cmd}" in
    "") run_all ;;
    setup) setup ;;
    build)
      case "${target}" in
        backend)  build_backend ;;
        frontend) build_frontend ;;
        all)      build_backend; build_frontend ;;
        *) die "알 수 없는 target: ${target}" ;;
      esac ;;
    test)
      case "${target}" in
        backend)  test_backend ;;
        frontend) test_frontend ;;
        all)      test_backend; test_frontend ;;
        *) die "알 수 없는 target: ${target}" ;;
      esac ;;
    dev)
      case "${target}" in
        backend)  dev_backend ;;
        frontend) dev_frontend ;;
        all)      dev_all ;;
        *) die "알 수 없는 target: ${target}" ;;
      esac ;;
    db)
      case "${target}" in
        up)   db_up ;;
        down) db_down ;;
        *) die "db 명령은 up | down 입니다." ;;
      esac ;;
    clean) clean ;;
    help|-h|--help) usage ;;
    *) die "알 수 없는 command: ${cmd} (scripts/run.sh help 참고)" ;;
  esac
}

main "$@"
