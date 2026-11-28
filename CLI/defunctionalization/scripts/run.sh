#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Select project sources without descending into build directories.
shopt -s nullglob
sources=(./*.hs)
for directory in app src test; do
    if [[ -d $directory ]]; then
        while IFS= read -r -d '' file; do
            sources+=("$file")
        done < <(find "$directory" -type f -name '*.hs' -print0)
    fi
done

printf '%s\n' '==> Format'
fourmolu --mode inplace "${sources[@]}"

printf '%s\n' '==> Lint'
hlint --no-exit-code "${sources[@]}"

printf '%s\n' '==> Build'
stack build

printf '%s\n' '==> Test'
stack test

printf '%s\n' '==> Run'
exec stack run -- "$@"
