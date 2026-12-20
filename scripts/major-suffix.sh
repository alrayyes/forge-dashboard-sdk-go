#!/usr/bin/env bash
# Usage: major-suffix.sh check | bump-breaking
#
# From v2 on, Go only accepts a release when the module path ends in its major
# version (https://go.dev/ref/mod#major-version-suffixes), so go.mod, the
# imports and the README have to move with every breaking change.
# release-please can't do it: its file updaters don't see the number in "/v15".
#
#   check          fails unless all of them carry the major of the next
#                  release. Needs full history and tags.
#   bump-breaking  moves them to one above the released major. regenerate.yml
#                  runs it when a regeneration is breaking. Running it again
#                  before that release changes nothing.
set -euo pipefail

# History (CHANGELOG, openspec) keeps the paths it was written with.
files=(. ':!CHANGELOG.md' ':!openspec' ':!scripts/major-suffix*')

die() { echo "$*" >&2; exit 1; }

module=$(sed -n 's|^module ||p' go.mod)
base=${module%/v[0-9]*}
version=$(sed -n 's|.*"\.": *"\([^"]*\)".*|\1|p' .release-please-manifest.json)
[ -n "$version" ] || die "no version in .release-please-manifest.json"
major=${version%%.*}

# The released major, plus one when a breaking change is waiting for release.
# On release-please's own pull request the manifest already names the new
# version, which has no tag yet.
next_major() {
  [ "$(git rev-parse --is-shallow-repository)" = false ] \
    || die "shallow clone: fetch the full history and tags first"
  if ! git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
    echo "$major"
    return
  fi
  local subjects bodies
  subjects=$(git log --format=%s "v$version..HEAD")
  bodies=$(git log --format=%b "v$version..HEAD")
  if grep -qE '^[a-z]+(\([^)]*\))?!:' <<<"$subjects" \
    || grep -qE '^BREAKING[ -]CHANGE:' <<<"$bodies"; then
    echo $((major + 1))
  else
    echo "$major"
  fi
}

case "${1:-}" in
  check)
    want=$(next_major)
    [ "$module" = "$base/v$want" ] \
      || die "go.mod says $module, but the next release is v$want: it needs $base/v$want"
    # Every mention of the module path, except the repository's own web URL.
    found=$(git grep -noE "(https://)?${base//./\\.}(/v[0-9]+)?" -- "${files[@]}")
    stale=$(grep -vE ":(https://.*|${base//./\\.}/v$want)$" <<<"$found" || true)
    [ -z "$stale" ] || die "these name the module without /v$want:
$stale"
    ;;
  bump-breaking)
    want=$((major + 1))
    git grep -lF "$base" -- "${files[@]}" | while IFS= read -r file; do
      sed -i -E \
        -e "s#https://$base#@@repo-url@@#g" \
        -e "s#$base(/v[0-9]+)?#$base/v$want#g" \
        -e "s#@@repo-url@@#https://$base#g" \
        "$file"
    done
    ;;
  *)
    die "usage: major-suffix.sh check | bump-breaking"
    ;;
esac
