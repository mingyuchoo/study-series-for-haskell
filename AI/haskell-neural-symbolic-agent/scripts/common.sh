#!/usr/bin/env bash

readonly ghc_version="${HASKELL_AGENT_GHC:-9.10.3}"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly root_dir
readonly package_name="haskell-agent"
readonly sources=(packages tests bench)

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
