#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$project_root"

source_paths=(apps packages test Setup.hs)

for tool in stack fourmolu hlint; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Required tool not found: %s\n' "$tool" >&2
    printf 'Install Stack and run: stack install fourmolu hlint\n' >&2
    exit 1
  fi
done

ensure_utf8_locale() {
  local charmap candidate
  if ! command -v locale >/dev/null 2>&1; then
    return 0
  fi
  charmap="$(locale charmap 2>/dev/null || true)"
  case "$charmap" in
    UTF-8|utf8|UTF8) return 0 ;;
  esac
  for candidate in C.UTF-8 C.utf8 en_US.UTF-8 UTF-8; do
    charmap="$(LC_ALL="$candidate" locale charmap 2>/dev/null || true)"
    case "$charmap" in
      UTF-8|utf8|UTF8)
        export LC_ALL="$candidate"
        export LANG="$candidate"
        return 0
        ;;
    esac
  done
}

run_step() {
  local label="$1"
  shift
  printf '\n==> %s\n' "$label"
  "$@"
}

ensure_utf8_locale

run_step 'Formatting' find "${source_paths[@]}" -type d -name .stack-work -prune -o -type f -name '*.hs' \
  -exec fourmolu --mode inplace {} +
run_step 'Linting' hlint "${source_paths[@]}"
run_step 'Building' stack build --test --no-run-tests
run_step 'Testing' stack test
run_step 'Running' stack exec tto-exe -- "$@"
