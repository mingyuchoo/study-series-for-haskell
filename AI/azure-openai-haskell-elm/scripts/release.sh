#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
    printf 'Usage: %s [image-tag]\n' "${0##*/}" >&2
    exit 2
fi

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
project_name=${root##*/}
image_tag=${1:-"$project_name:latest"}

if ! command -v docker >/dev/null 2>&1; then
    printf 'Required command not found: docker\n' >&2
    exit 1
fi

bash "$root/scripts/run.sh" --check

printf '\n==> Building Docker image %s\n' "$image_tag"
docker build --build-arg "PROJECT_NAME=$project_name" \
    --tag "$image_tag" --file "$root/docker/Dockerfile" "$root"
