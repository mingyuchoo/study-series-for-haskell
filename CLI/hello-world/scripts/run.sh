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

build_dir=$(mktemp -d)
trap 'rm -rf -- "$build_dir"' EXIT
program="$build_dir/hello-world"

printf '%s\n' '==> Build'
ghc --make HelloWorld.hs -outputdir "$build_dir" -o "$program"

printf '%s\n' '==> Test'
output=$("$program")
if [[ $output != 'Hello, Haskell!' ]]; then
    printf 'Unexpected program output: %s\n' "$output" >&2
    exit 1
fi

printf '%s\n' '==> Run'
"$program" "$@"
