#!/usr/bin/env bash
# Usage: classify-spec.sh BEFORE.yaml AFTER.yaml
# Prints the commit message for a spec regeneration: a breaking change gets
# `feat(spec)!:` and a BREAKING CHANGE footer, any other difference `feat(spec):`,
# none `fix(spec):`. oasdiff's own breaking-change ruleset decides, never a
# heuristic over the generated code (rules/sdk-generation.md's "Versioning
# tracks the contract, not the commits").
set -euo pipefail
before="$1"
after="$2"

breaking_out="$(mktemp)"
trap 'rm -f "$breaking_out"' EXIT
set +e
oasdiff breaking "$before" "$after" --fail-on ERR > "$breaking_out" 2>&1
breaking=$?
set -e
diff_json=$(oasdiff diff "$before" "$after" -f json)

if [ "$breaking" -ne 0 ]; then
  echo "feat(spec)!: regenerate client from forge-dashboard openapi.yaml"
  echo
  echo "BREAKING CHANGE: forge-dashboard's spec removed or"
  echo "narrowed something a client may depend on:"
  echo
  cat "$breaking_out"
elif [ -n "$diff_json" ] && [ "$diff_json" != "{}" ]; then
  echo "feat(spec): regenerate client from forge-dashboard openapi.yaml"
else
  echo "fix(spec): regenerate client from forge-dashboard openapi.yaml"
fi
