#!/usr/bin/env bash
# Checks scripts/major-suffix.sh against a throwaway repository: go.mod and
# every path naming the module must carry the major of the next release, or
# `go get` rejects the tag (https://go.dev/ref/mod#major-version-suffixes).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
script="$PWD/scripts/major-suffix.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $1" >&2; exit 1; }

mod=github.com/alrayyes/forge-dashboard-sdk-go
url="https://$mod/actions"

g() { git -C "$tmp/repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath=/dev/null "$@"; }

check() { (cd "$tmp/repo" && "$script" check); }

# fixture SUFFIX: a repository released as v14.2.0, naming the module with
# SUFFIX ("/v14", or "" for none).
fixture() {
  rm -rf "$tmp/repo"
  mkdir -p "$tmp/repo"
  g init -q
  echo "module $mod$1" >"$tmp/repo/go.mod"
  printf 'package x\n\nimport _ "%s%s/internal/y"\n' "$mod" "$1" >"$tmp/repo/x.go"
  printf '[CI](%s)\n[ref](https://pkg.go.dev/%s%s)\ngo get %s%s@latest\n' \
    "$url" "$mod" "$1" "$mod" "$1" >"$tmp/repo/README.md"
  echo "go get $mod@v1.0.0" >"$tmp/repo/CHANGELOG.md"
  echo '{ ".": "14.2.0" }' >"$tmp/repo/.release-please-manifest.json"
  g add -A
  g commit -qm "chore(main): release 14.2.0"
  g tag v14.2.0
}

commit() { g commit -q --allow-empty -m "$1" ${2:+-m "$2"}; }

fixture /v14
check || fail "matching suffix rejected"
commit "feat: an addition"
check || fail "a plain feat asked for a new major"

fixture ""
check 2>/dev/null && fail "module path without a suffix accepted"

fixture /v14
echo "go get $mod@latest" >>"$tmp/repo/README.md"
g commit -qam "docs: x"
check 2>/dev/null && fail "unsuffixed go get line in the README accepted"

fixture /v14
commit "feat(spec)!: drop a field"
check 2>/dev/null && fail "breaking subject since the last release accepted on /v14"

fixture /v14
commit "feat: drop a field" "BREAKING CHANGE: gone"
check 2>/dev/null && fail "BREAKING CHANGE footer since the last release accepted on /v14"

# The release pull request: the manifest names a version that has no tag yet.
fixture /v14
echo '{ ".": "15.0.0" }' >"$tmp/repo/.release-please-manifest.json"
g commit -qam "chore(main): release 15.0.0"
check 2>/dev/null && fail "release of 15.0.0 accepted with a /v14 module path"

fixture /v14
(cd "$tmp/repo" && "$script" bump-breaking)
grep -qx "module $mod/v15" "$tmp/repo/go.mod" || fail "go.mod not bumped"
grep -qF "\"$mod/v15/internal/y\"" "$tmp/repo/x.go" || fail "import not bumped"
grep -qF "go get $mod/v15@latest" "$tmp/repo/README.md" || fail "README go get not bumped"
grep -qF "https://pkg.go.dev/$mod/v15)" "$tmp/repo/README.md" || fail "pkg.go.dev link not bumped"
grep -qF "($url)" "$tmp/repo/README.md" || fail "repository URL rewritten"
grep -qF "$mod@v1.0.0" "$tmp/repo/CHANGELOG.md" || fail "CHANGELOG rewritten"
g commit -qam "feat(spec)!: drop a field"
check || fail "bumped tree rejected before its release"
(cd "$tmp/repo" && "$script" bump-breaking)
g diff --quiet || fail "a second breaking change before the release bumped again"
echo '{ ".": "15.0.0" }' >"$tmp/repo/.release-please-manifest.json"
g commit -qam "chore(main): release 15.0.0"
check || fail "release pull request for 15.0.0 rejected on /v15"

# Without history and tags the breaking commits can't be seen.
fixture /v14
commit "feat: x"
git clone -q --depth 1 "file://$tmp/repo" "$tmp/shallow"
(cd "$tmp/shallow" && "$script" check) 2>/dev/null && fail "shallow clone accepted"

# Regeneration does the bump, and CI runs the check with the history it needs.
grep -q 'major-suffix\.sh bump-breaking' .github/workflows/regenerate.yml || fail "regenerate.yml does not bump"
grep -q 'major-suffix\.sh check' .github/workflows/ci.yml || fail "ci.yml does not check"

echo ok
