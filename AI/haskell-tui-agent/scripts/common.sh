#!/usr/bin/env bash

readonly ghc_version="${HASKELL_AGENT_GHC:-9.10.3}"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly root_dir
readonly package_name="haskell-agent"
readonly sources=(packages tests bench)
readonly liquid_project="cabal.project.liquid"
readonly liquid_build_dir="dist-newstyle/liquid"
readonly liquid_targets=(lib:kernel lib:identity lib:chat)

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

use_utf8_locale() {
  [ "$(locale charmap 2>/dev/null)" = "UTF-8" ] && return
  local candidate
  for candidate in C.UTF-8 en_US.UTF-8; do
    if [ "$(LC_ALL="$candidate" locale charmap 2>/dev/null)" = "UTF-8" ]; then
      export LC_ALL="$candidate"
      return
    fi
  done
  fail "no UTF-8 locale is available (the sources are UTF-8); install one, for example with 'sudo locale-gen en_US.UTF-8'"
}

require_toolchain() {
  has ghc || fail "ghc is not installed; see https://www.haskell.org/ghcup/"
  has cabal || fail "cabal is not installed; see https://www.haskell.org/ghcup/"
  local found
  found="$(ghc --numeric-version)"
  [ "$found" = "$ghc_version" ] \
    || fail "GHC $ghc_version is required but $found is active; run 'ghcup install ghc $ghc_version && ghcup set ghc $ghc_version' or set HASKELL_AGENT_GHC"
}

install_tool() {
  has "$1" && return
  step "Installing $1"
  cabal install "$1" --overwrite-policy=always
  has "$1" || fail "$1 was installed but is not on PATH; add cabal's bin directory ($(cabal path --installdir 2>/dev/null || echo '~/.local/bin')) to PATH"
}

liquid_cabal() {
  cabal "$1" --project-file="$liquid_project" --builddir="$liquid_build_dir" "${@:2}"
}

require_solver() {
  has z3 && return
  local hint="download it from https://github.com/Z3Prover/z3/releases"
  if has brew; then
    hint="run 'brew install z3'"
  elif has apt-get; then
    hint="run 'sudo apt-get install z3'"
  elif has dnf; then
    hint="run 'sudo dnf install z3'"
  elif has pacman; then
    hint="run 'sudo pacman -S z3'"
  fi
  fail "z3 is not installed (LiquidHaskell needs it); $hint, or pass --skip-liquid"
}

install_dependencies() {
  step "Installing dependencies for GHC $ghc_version"
  cabal update
  install_tool fourmolu
  install_tool hlint
  cabal build all --only-dependencies --enable-tests --enable-benchmarks
}

install_liquid_dependencies() {
  step "Installing LiquidHaskell (the first build takes a while)"
  liquid_cabal build "${liquid_targets[@]}" --only-dependencies
}

format_code() {
  step "Formatting"
  has fourmolu || fail "fourmolu is not installed; run 'cabal install fourmolu'"
  fourmolu --quiet --mode inplace "${sources[@]}"
  fourmolu --quiet --mode check "${sources[@]}"
}

lint_code() {
  step "Linting"
  has hlint || fail "hlint is not installed; run 'cabal install hlint'"
  hlint "${sources[@]}"
}

verify_code() {
  step "Verifying ${liquid_targets[*]} with LiquidHaskell"
  require_solver
  liquid_cabal build "${liquid_targets[@]}"
}

build_code() {
  step "Building"
  cabal build all --enable-tests --enable-benchmarks
}

test_code() {
  step "Testing"
  cabal test all
}
