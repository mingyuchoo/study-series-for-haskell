#!/usr/bin/env bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--check]\n  --check  Run checks without starting the server.\n' "${0##*/}"
}

check_only=false
if (( $# > 1 )); then
    usage >&2
    exit 2
fi
case "${1:-}" in
    '') ;;
    --check) check_only=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tools=(elm elm-format elm-review node fourmolu stylish-haskell hlint stack)
if [[ -d "$root/frontend/tests" ]]; then
    tools+=(elm-test)
fi
for tool in "${tools[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'Required command not found: %s\n' "$tool" >&2
        exit 1
    fi
done

printf '\n==> Frontend: format, lint, build and test\n'
cd -- "$root/frontend"
elm_sources=(src review/src)
if [[ -d tests ]]; then
    elm_sources+=(tests)
fi
elm-format "${elm_sources[@]}" --yes
elm-review --config review
elm make src/Main.elm --output=public/elm.js --optimize
if [[ -d tests ]]; then
    elm-test
else
    printf 'No Elm test suite. Checking the generated JavaScript bundle.\n'
    if [[ ! -s public/elm.js ]]; then
        printf 'Expected a nonempty public/elm.js.\n' >&2
        exit 1
    fi
    node --check public/elm.js
fi

printf '\n==> Backend: format, lint, build and test\n'
cd -- "$root/backend"
haskell_sources=(app src)
if [[ -d test ]]; then
    haskell_sources+=(test)
fi
# Use a shell wrapper so a formatter failure propagates through find.
find "${haskell_sources[@]}" -type f -name '*.hs' -exec bash -c '
    fourmolu --mode inplace --config fourmolu.yaml "$@"
' bash {} +
stylish-haskell --config .stylish-haskell.yaml --recursive --inplace "${haskell_sources[@]}"
# Report existing HLint hints and continue to the build.
hlint --no-exit-code "${haskell_sources[@]}"

mkdir -p static
cp -- ../frontend/public/index.html ../frontend/public/elm.js static/
stack build
stack test

if ! "$check_only"; then
    printf '\n==> Starting the backend with the Elm frontend\n'
    exec stack exec backend-exe
fi
