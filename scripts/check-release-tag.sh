#!/bin/bash
# Refuses a release tag that would publish a mistake. Run by the release workflow before
# anything is built; also usable locally before pushing a tag:
#   scripts/check-release-tag.sh v1.2.0 [commit]
#
# A tag passes when it is a plain version (v1.2.3), its commit is on main, no other version
# tag already points at that commit, and it is newer than every existing version tag.
set -euo pipefail

TAG="${1:?Usage: scripts/check-release-tag.sh <tag> [commit]}"
COMMIT="${2:-$(git rev-list -n 1 "$TAG")}"
MAIN_REF="${MAIN_REF:-origin/main}"

fail() {
  echo "::error::$1"
  exit 1
}

[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$TAG isn't a version tag like v1.2.0."

git merge-base --is-ancestor "$COMMIT" "$MAIN_REF" ||
  fail "$TAG points at a commit that isn't on main. Tag a commit from main."

ALREADY=$(git tag --points-at "$COMMIT" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | grep -vx "$TAG" || true)
[ -z "$ALREADY" ] ||
  fail "$TAG points at the same commit as $(echo "$ALREADY" | tr '\n' ' ')- that is already released. Merge new changes first."

NEWEST=$(git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | grep -vx "$TAG" | sort -V | tail -n 1 || true)
if [ -n "$NEWEST" ] && [ "$(printf '%s\n%s\n' "$NEWEST" "$TAG" | sort -V | tail -n 1)" != "$TAG" ]; then
  fail "$TAG isn't newer than the latest release, $NEWEST."
fi

echo "$TAG is OK to release."
