#!/usr/bin/env bash
set -euo pipefail

readonly ghc_version="${HASKELL_AGENT_GHC:-9.10.3}"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
caller_dir="$(pwd)"
readonly root_dir caller_dir
readonly package_name="haskell-agent"
readonly sources=(packages tests bench)

skip_install=false
skip_run=false

usage() {
  cat <<USAGE
Usage: scripts/run.sh [--skip-install] [--skip-run]

Installs dependencies, formats, lints, builds and tests $package_name,
then opens its terminal UI (only when run from an interactive terminal).

Options:
  --skip-install  Do not update the package index or build dependencies.
  --skip-run      Stop after the tests.
  -h, --help      Show this help.

Environment:
  HASKELL_AGENT_GHC  GHC version to require (default: 9.10.3).

Examples:
  scripts/run.sh
  scripts/run.sh --skip-install
  scripts/run.sh --skip-run
USAGE
}

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --skip-install) skip_install=true ;;
      --skip-run) skip_run=true ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; fail "unknown option: $1" ;;
    esac
    shift
  done
}

step() {
  printf '\n==> %s\n' "$1"
}

fail() {
  printf 'error: %s\n' "$1" >&2
  exit 1
}

has() {
  command -v "$1" >/dev/null 2>&1
}

require_toolchain() {
  has ghc || fail "ghc is not installed; see https://www.haskell.org/ghcup/"
  has cabal || fail "cabal is not installed; see https://www.haskell.org/ghcup/"
  local found
  found="$(ghc --numeric-version)"
  [ "$found" = "$ghc_version" ] \
    || fail "GHC $ghc_version is required but $found is active; run 'ghcup install ghc $ghc_version && ghcup set ghc $ghc_version' or set HASKELL_AGENT_GHC"
}

install_dependencies() {
  step "Installing dependencies for GHC $ghc_version"
  cabal update
  cabal build all --only-dependencies --enable-tests --enable-benchmarks
}

format_code() {
  step "Formatting"
  has fourmolu || fail "fourmolu is not installed; run 'ghcup install fourmolu' or 'cabal install fourmolu'"
  fourmolu --quiet --mode inplace "${sources[@]}"
  fourmolu --quiet --mode check "${sources[@]}"
}

lint_code() {
  step "Linting"
  has hlint || fail "hlint is not installed; run 'cabal install hlint'"
  hlint "${sources[@]}"
}

build_code() {
  step "Building"
  cabal build all --enable-tests --enable-benchmarks
}

test_code() {
  step "Testing"
  cabal test all
}

run_application() {
  if [ ! -t 0 ] || [ ! -t 1 ]; then
    step "Skipping the terminal UI (not an interactive terminal)"
    return
  fi
  step "Opening the $package_name terminal UI"
  local executable
  executable="$(cabal list-bin "exe:$package_name")"
  cd "$caller_dir"
  "$executable"
}

main() {
  parse_arguments "$@"
  require_toolchain
  cd "$root_dir"
  if [ "$skip_install" = false ]; then
    install_dependencies
  fi
  format_code
  lint_code
  build_code
  test_code
  if [ "$skip_run" = false ]; then
    run_application
  fi
}

main "$@"
