#!/usr/bin/env bash
# Checks scripts/classify-spec.sh against two small specs: removing a field
# must read as breaking, adding only must not, identical must be a fix.
# Uses oasdiff from PATH, else installs the pinned release into a temp dir.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if ! command -v oasdiff >/dev/null; then
  ./scripts/install-oasdiff.sh "$tmp"
  export PATH="$tmp:$PATH"
fi

fail() { echo "FAIL: $1" >&2; exit 1; }

spec() { # spec FILE REQUIRED_LIST PROPERTY_LINES
  cat > "$1" <<YAML
openapi: 3.0.3
info: {title: t, version: "1"}
paths:
  /thing:
    get:
      responses:
        "200":
          description: ok
          content:
            application/json:
              schema:
                type: object
                required: [$2]
                properties:
$3
YAML
}

spec "$tmp/base.yaml" "id, name" "                  id: {type: string}
                  name: {type: string}"
spec "$tmp/removed.yaml" "id" "                  id: {type: string}"
spec "$tmp/added.yaml" "id, name" "                  id: {type: string}
                  name: {type: string}
                  extra: {type: string}"

out=$(./scripts/classify-spec.sh "$tmp/base.yaml" "$tmp/removed.yaml")
echo "$out" | head -1 | grep -q '^feat(spec)!:' || fail "removed field not flagged breaking: $out"
echo "$out" | grep -q '^BREAKING CHANGE:' || fail "no BREAKING CHANGE footer"

out=$(./scripts/classify-spec.sh "$tmp/base.yaml" "$tmp/added.yaml")
echo "$out" | head -1 | grep -q '^feat(spec):' || fail "addition not a plain feat: $out"
echo "$out" | grep -q 'BREAKING' && fail "addition marked breaking"

out=$(./scripts/classify-spec.sh "$tmp/base.yaml" "$tmp/base.yaml")
echo "$out" | head -1 | grep -q '^fix(spec):' || fail "identical not a fix: $out"
echo ok
