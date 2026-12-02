#!/usr/bin/env bash
# Installs what is missing, then formats, lints, builds, tests and runs the server.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

COMPOSE_FILE=docker/docker-compose.yaml
LOCAL_BIN="$HOME/.local/bin" # where `stack install` puts executables

have() { command -v "$1" >/dev/null 2>&1; }

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif have sudo; then
    sudo "$@"
  else
    die "Root privileges are required to run: $*"
  fi
}

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# ---------------------------------------------------------------------------
# 1. Dependencies
# ---------------------------------------------------------------------------

install_stack() {
  have stack && return
  printf 'Installing stack...\n'
  if have ghcup; then
    ghcup install stack
  elif have brew; then
    brew install haskell-stack
  else
    die 'stack not found. Install it from https://docs.haskellstack.org/ (or via GHCup) and rerun.'
  fi
  have stack || die 'stack was installed but is not on PATH. Open a new shell and rerun.'
}

# Homebrew's libpq is keg-only, so pg_config is not on PATH by default.
use_brew_libpq() {
  have brew || return 1
  local formula prefix
  for formula in libpq postgresql; do
    if prefix="$(brew --prefix "$formula" 2>/dev/null)" && [ -x "$prefix/bin/pg_config" ]; then
      export PATH="$prefix/bin:$PATH"
      export PKG_CONFIG_PATH="$prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
      return 0
    fi
  done
  return 1
}

# postgresql-libpq needs pg_config to build.
install_libpq() {
  have pg_config && return
  use_brew_libpq && return
  printf 'Installing the PostgreSQL client library (libpq)...\n'
  if have brew; then
    brew install libpq
    use_brew_libpq || true
  elif have apt-get; then
    as_root apt-get update
    as_root apt-get install -y libpq-dev pkg-config
  elif have dnf; then
    as_root dnf install -y libpq-devel pkgconf-pkg-config
  elif have pacman; then
    as_root pacman -S --noconfirm --needed postgresql-libs pkgconf
  fi
  have pg_config || die 'pg_config not found. Install the PostgreSQL client library (libpq) and rerun.'
}

install_haskell_tool() {
  local tool=$1
  have "$tool" && return
  printf 'Installing %s...\n' "$tool"
  if have brew && brew install "$tool"; then
    :
  else
    stack install "$tool"
  fi
  have "$tool" || die "$tool was installed but is not on PATH."
}

# Starts the compose service unless something already listens on its port.
start_service() {
  local service=$1 port=$2
  if port_open "$port"; then
    printf 'Port %s is already in use; using it for %s.\n' "$port" "$service"
    return
  fi
  have docker || die "Nothing is listening on port $port and docker is not installed. Start $service yourself or install Docker, then rerun."
  printf 'Starting %s with Docker Compose...\n' "$service"
  docker compose -f "$COMPOSE_FILE" up -d --wait "$service"
}

printf 'Installing dependencies...\n'
export PATH="$LOCAL_BIN:$PATH"
install_stack
install_libpq
for tool in fourmolu stylish-haskell hlint; do
  install_haskell_tool "$tool"
done
start_service postgres 5432
start_service redis 6379

# ---------------------------------------------------------------------------
# 2. Format
# ---------------------------------------------------------------------------

printf 'Formatting Haskell sources...\n'
find Setup.hs src app test -type f -name '*.hs' -exec bash -e -c '
  for file do
    fourmolu --mode inplace --config fourmolu.yaml "$file"
    stylish-haskell -c .stylish-haskell.yaml -i "$file"
  done
' bash {} +

# ---------------------------------------------------------------------------
# 3. Lint
# ---------------------------------------------------------------------------

printf 'Linting Haskell sources...\n'
hlint --no-exit-code Setup.hs src app test

# ---------------------------------------------------------------------------
# 4. Build
# ---------------------------------------------------------------------------

printf 'Building...\n'
stack build

# ---------------------------------------------------------------------------
# 5. Test
# ---------------------------------------------------------------------------

printf 'Running tests against local PostgreSQL and Redis (the tests flush Redis)...\n'
stack test --rerun-tests

# ---------------------------------------------------------------------------
# 6. Run
# ---------------------------------------------------------------------------

printf 'Starting the server...\n'
exec stack exec run-server -- "$@"
