#!/usr/bin/env bash
# Update pkgs/sources.json to a clove release (default: latest).
# Hashes come from the release's checksums.txt.
# Usage: nix run .#update [-- vX.Y.Z]
set -euo pipefail

repo=pierre-borckmans/clove
root=$(git rev-parse --show-toplevel)
sources="$root/pkgs/sources.json"

tag=${1:-}
if [ -z "$tag" ]; then
  tag=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | jq -r .tag_name)
fi
version=${tag#v}

checksums=$(curl -fsSL "https://github.com/$repo/releases/download/v$version/checksums.txt")

new=$(jq --arg v "$version" '.version = $v' "$sources")
for system in $(jq -r '.assets | keys[]' "$sources"); do
  target=$(jq -r --arg s "$system" '.assets[$s].target' "$sources")
  file="clove-v$version-$target.tar.gz"
  hex=$(awk -v f="$file" '$2 == f { print $1 }' <<<"$checksums")
  if [ -z "$hex" ]; then
    echo "error: $file missing from v$version checksums" >&2
    exit 1
  fi
  sri=$(nix hash convert --hash-algo sha256 --to sri "$hex")
  new=$(jq --arg s "$system" --arg h "$sri" '.assets[$s].hash = $h' <<<"$new")
done

printf '%s\n' "$new" >"$sources"
echo "clove -> $version"
