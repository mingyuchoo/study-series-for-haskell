#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
caller_dir="$(pwd)"
readonly caller_dir

skip_install=false
skip_verify=false
skip_run=false
install_missing_tools=false

usage() {
  cat <<USAGE
Usage: scripts/run.sh [--install-tools] [--skip-install] [--skip-verify] [--skip-run]

Installs dependencies, formats, lints, builds, verifies (LiquidHaskell) and
tests $package_name, then opens its terminal UI (only when run from an
interactive terminal).

Options:
  --install-tools  Install missing tools first: GHC and cabal (through ghcup),
                   fourmolu and hlint (through cabal) and z3 (through the
                   system package manager, which may ask for sudo).
  --skip-install   Do not update the package index or build dependencies.
  --skip-verify    Do not verify the refinement types with LiquidHaskell.
  --skip-run       Stop after the tests.
  -h, --help       Show this help.

Environment:
  HASKELL_AGENT_GHC  GHC version to require (default: 9.10.3).

Examples:
  scripts/run.sh
  scripts/run.sh --install-tools
  scripts/run.sh --skip-install --skip-verify
  scripts/run.sh --skip-run
USAGE
}

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --install-tools) install_missing_tools=true ;;
      --skip-install) skip_install=true ;;
      --skip-verify) skip_verify=true ;;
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
  local verify=verify
  if [ "$skip_verify" = true ]; then
    verify=plain
  fi
  if [ "$install_missing_tools" = true ]; then
    install_tools "$verify"
  fi
  require_toolchain
  cd "$root_dir"
  if [ "$skip_install" = false ]; then
    install_dependencies
    if [ "$verify" = verify ]; then
      install_verifier
    fi
  fi
  format_code
  lint_code
  build_code
  if [ "$verify" = verify ]; then
    verify_code
  fi
  test_code
  if [ "$skip_run" = false ]; then
    run_application
  fi
}

main "$@"
