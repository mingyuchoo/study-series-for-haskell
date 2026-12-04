#!/usr/bin/env bash

readonly ghc_version="${HASKELL_AGENT_GHC:-9.10.3}"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly root_dir
readonly package_name="haskell-agent"
readonly sources=(packages tests bench)
readonly liquid_project="cabal.project.liquid"
readonly liquid_build_dir="dist-newstyle/liquid"
readonly verified_libraries=(
  lib:haskell-agent-kernel
  lib:haskell-agent-identity
  lib:haskell-agent-chat
  lib:haskell-agent-reasoning
)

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

solver_hint() {
  case "$(uname -s)" in
    Darwin) printf "run 'brew install z3'" ;;
    *) printf "run 'sudo apt-get install z3' (or your distribution's equivalent)" ;;
  esac
}

require_solver() {
  has z3 || fail "z3 is not installed; $(solver_hint), rerun with --install-tools or pass --skip-verify"
}

install_solver() {
  if has brew; then
    brew install z3
  elif has apt-get; then
    sudo apt-get install --yes z3
  elif has dnf; then
    sudo dnf install --assumeyes z3
  elif has pacman; then
    sudo pacman -S --noconfirm z3
  else
    fail "no supported package manager found; install z3 from https://github.com/Z3Prover/z3/releases"
  fi
}

install_tools() {
  step "Installing missing tools"
  if ! has ghc || [ "$(ghc --numeric-version)" != "$ghc_version" ]; then
    has ghcup || fail "ghcup is not installed; see https://www.haskell.org/ghcup/"
    ghcup install ghc "$ghc_version" --set
  fi
  if ! has cabal; then
    has ghcup || fail "ghcup is not installed; see https://www.haskell.org/ghcup/"
    ghcup install cabal
  fi
  has fourmolu && has hlint || cabal update
  has fourmolu || cabal install fourmolu --overwrite-policy=always
  has hlint || cabal install hlint --overwrite-policy=always
  if [ "${1:-verify}" = verify ]; then
    has z3 || install_solver
  fi
}

liquid_cabal() {
  local command="$1"
  shift
  cabal "$command" --project-file "$liquid_project" --builddir "$liquid_build_dir" "$@"
}

install_dependencies() {
  step "Installing dependencies for GHC $ghc_version"
  cabal update
  cabal build all --only-dependencies --enable-tests --enable-benchmarks
}

install_verifier() {
  step "Installing LiquidHaskell for GHC $ghc_version"
  liquid_cabal build "${verified_libraries[@]}" --only-dependencies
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

verify_code() {
  step "Verifying refinement types with LiquidHaskell"
  require_solver
  liquid_cabal build "${verified_libraries[@]}"
}

test_code() {
  step "Testing"
  cabal test all
}
