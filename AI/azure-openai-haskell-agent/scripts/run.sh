#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--check]\n  --check  Run all checks without starting the server.\n' "${0##*/}"
}

check_only=false
case "${1:-}" in
  '') ;;
  --check) check_only=true ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
if (( $# > 1 )); then
  usage >&2
  exit 2
fi

for tool in stack fourmolu stylish-haskell hlint node pnpm; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$tool" >&2
    exit 1
  fi
done

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
shopt -s nullglob

printf '\n==> Frontend: install, format, lint, build and test\n'
cd -- "$root/frontend"
pnpm install --frozen-lockfile
pnpm dlx prettier@3.6.2 --single-quote --no-semi --write src index.html vite.config.ts eslint.config.js
pnpm run lint
pnpm run build
if node -e 'process.exit(require("./package.json").scripts?.test ? 0 : 1)'; then
  pnpm run test
else
  printf 'No frontend test script. Checking the generated HTML and JavaScript bundle.\n'
  bundles=(dist/assets/*.js)
  if [[ ! -s dist/index.html ]] || (( ${#bundles[@]} == 0 )); then
    printf 'Expected a generated index.html and JavaScript bundle.\n' >&2
    exit 1
  fi
  for bundle in "${bundles[@]}"; do
    node --check "$bundle"
  done
fi

printf '\n==> Backend: format, lint, build and test\n'
cd -- "$root/backend"
source_dirs=(app src)
if [[ -d test ]]; then
  source_dirs+=(test)
fi
# Find source files without touching Stack build products.
find "${source_dirs[@]}" -name '*.hs' -type f -exec bash -c '
  set -e
  fourmolu --mode inplace --config fourmolu.yaml "$@"
  stylish-haskell --config .stylish-haskell.yaml -i "$@"
' bash {} +
# Report existing HLint suggestions without blocking the build.
hlint --no-exit-code "${source_dirs[@]}"
mkdir -p static
cp -R -- ../frontend/dist/. static/
stack build
stack test

if ! "$check_only"; then
  printf '\n==> Starting the app at http://localhost:8000\n'
  exec stack exec backend-exe
fi
