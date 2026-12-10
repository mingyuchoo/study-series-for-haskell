#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
caller_dir="$(pwd)"
readonly caller_dir

skip_install=false
skip_liquid=false
skip_run=false

usage() {
  cat <<USAGE
Usage: scripts/run.sh [--skip-install] [--skip-liquid] [--skip-run]

Installs dependencies, formats, lints, verifies with LiquidHaskell, builds and
tests $package_name, then opens its terminal UI (only when run from an
interactive terminal).

Options:
  --skip-install  Do not update the package index, install fourmolu or hlint,
                  or build dependencies.
  --skip-liquid   Do not verify with LiquidHaskell (which needs z3 on PATH).
  --skip-run      Stop after the tests.
  -h, --help      Show this help.

Environment:
  HASKELL_AGENT_GHC  GHC version to require (default: 9.10.3).

Examples:
  scripts/run.sh
  scripts/run.sh --skip-install
  scripts/run.sh --skip-liquid --skip-run
USAGE
}

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --skip-install) skip_install=true ;;
      --skip-liquid) skip_liquid=true ;;
      --skip-run) skip_run=true ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; fail "unknown option: $1" ;;
    esac
    shift
  done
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
  use_utf8_locale
  require_toolchain
  cd "$root_dir"
  if [ "$skip_liquid" = false ]; then
    require_solver
  fi
  if [ "$skip_install" = false ]; then
    install_dependencies
    if [ "$skip_liquid" = false ]; then
      install_liquid_dependencies
    fi
  fi
  format_code
  lint_code
  if [ "$skip_liquid" = false ]; then
    verify_code
  fi
  build_code
  test_code
  if [ "$skip_run" = false ]; then
    run_application
  fi
}

main "$@"
