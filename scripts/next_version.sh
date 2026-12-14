#!/usr/bin/env bash
# Prints the tag the next automatic release gets, or nothing when HEAD is already released.
#
#   HEAD has a v* tag       -> nothing (it was released already, or is being released by hand)
#   no vX.Y.Z tags at all   -> v1.1.0
#   otherwise               -> the highest vX.Y.Z tag (sort -V) with its patch number plus one
#
# Run inside the repository, with its tags fetched. Used by .github/workflows/auto-release.yml.
set -euo pipefail

if [ -n "$(git tag --points-at HEAD --list 'v*')" ]; then
  exit 0
fi

latest=$(git tag --list 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)
if [ -z "$latest" ]; then
  echo v1.1.0
  exit 0
fi

[[ "$latest" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]
major=$((10#${BASH_REMATCH[1]})) minor=$((10#${BASH_REMATCH[2]})) patch=$((10#${BASH_REMATCH[3]} + 1))
# Android's version code is built from the parts, so each must stay below 1000 (see android-release.yml)
if (( patch >= 1000 )); then
  echo "After $latest the patch number would reach 1000: push a v$major.$((minor + 1)).0 tag by hand." >&2
  exit 1
fi
echo "v$major.$minor.$patch"
