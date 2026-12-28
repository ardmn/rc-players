#!/usr/bin/env bash
# Runs a bash script, given on standard input, in the official Swift toolchain image with this
# repository mounted at its own path:
#
#   scripts/swift-container.sh <<< 'swift test'
#
# CI uses this rather than a job's `container:`, which can name only one registry: AWS's mirror of
# the Docker official images refuses some pulls ("Data limit exceeded") and Docker Hub rate-limits
# anonymous ones per runner IP, and either fails the job before its first step. Here a registry that
# refuses leaves the next to try.
set -euo pipefail

TAG=6.4-noble
REGISTRIES=(
  public.ecr.aws/docker/library
  mirror.gcr.io/library
  docker.io/library
)

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# The image that an earlier step of the job pulled, or the first that can be pulled.
find_image() {
  local registry
  for registry in "${REGISTRIES[@]}"; do
    if docker image inspect "$registry/swift:$TAG" >/dev/null 2>&1; then
      echo "$registry/swift:$TAG"
      return
    fi
  done
  for registry in "${REGISTRIES[@]}"; do
    if docker pull --quiet "$registry/swift:$TAG" >&2; then
      echo "$registry/swift:$TAG"
      return
    fi
    echo "::warning::$registry refused swift:$TAG" >&2
  done
  echo "::error::no registry has swift:$TAG" >&2
  return 1
}

# All of it first: a command in the script would otherwise read the rest of the script as its input.
script=$(cat)
image=$(find_image)
exec docker run --rm --env CI --volume "$root:$root" --workdir "$root" "$image" \
  bash -euo pipefail -c "$script"
