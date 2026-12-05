#!/usr/bin/env bash
# Checks scripts/sweep-release-prs.sh against a fake `gh` and a stub merge
# script, so the choice per release pull request (merge, bring up to date,
# leave alone) is tested without GitHub. Run from the repo root.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# A fake gh: `pr list` prints $FAKE_LIST (url<TAB>state lines), `pr
# update-branch` exits $FAKE_UPDATE_RC. Every call is logged.
cat >"$tmp/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >>"$FAKE_LOG"
case "$1 $2" in
  "pr list") printf '%b' "$FAKE_LIST" ;;
  "pr update-branch") echo "update refused"; exit "${FAKE_UPDATE_RC:-0}" ;;
esac
GH
# A stub for merge-pr.sh: logs the PR it was given and exits $FAKE_MERGE_RC.
cat >"$tmp/merge" <<'MERGE'
#!/usr/bin/env bash
echo "merge $PR_URL" >>"$FAKE_LOG"
exit "${FAKE_MERGE_RC:-0}"
MERGE
chmod +x "$tmp/gh" "$tmp/merge"

P=https://github.com/alrayyes/forge-dashboard-sdk-go/pull
failures=0

# run <name> <list> <want rc> <want calls (| separated)> [want output]
run() {
  local name=$1 list=$2 want_rc=$3 want_calls=$4 want_out=${5:-}
  : >"$tmp/log"
  local rc=0 output
  output=$(PATH="$tmp:$PATH" GH_TOKEN=secret-token FAKE_LOG="$tmp/log" FAKE_LIST=$list \
    MERGE_SCRIPT="$tmp/merge" ./scripts/sweep-release-prs.sh 2>&1) || rc=$?
  local calls
  calls=$(paste -sd'|' "$tmp/log")
  if [ "$rc" != "$want_rc" ]; then
    echo "FAIL $name: exit $rc, want $want_rc" >&2; failures=$((failures + 1)); return
  fi
  if [ "$calls" != "$want_calls" ]; then
    echo "FAIL $name: calls '$calls', want '$want_calls'" >&2; failures=$((failures + 1)); return
  fi
  if [ -n "$want_out" ] && ! grep -q "$want_out" <<<"$output"; then
    echo "FAIL $name: output lacks '$want_out'" >&2; failures=$((failures + 1)); return
  fi
  if grep -q secret-token <<<"$output"; then
    echo "FAIL $name: token printed" >&2; failures=$((failures + 1)); return
  fi
  echo "ok $name"
}

LIST="gh pr list --head release-please--branches--main --state open --json url,mergeStateStatus"
LIST="$LIST --jq .[] | [.url, .mergeStateStatus] | @tsv"

run "does nothing when no release pull request is open" "" 0 "$LIST"
run "hands a clean pull request to the merge script" "$P/1\tCLEAN\n" 0 "$LIST|merge $P/1"
run "hands an unstable one over (only a non-required check is red)" "$P/1\tUNSTABLE\n" 0 "$LIST|merge $P/1"
run "hands a blocked one over so the merge script re-arms or refuses" "$P/1\tBLOCKED\n" 0 "$LIST|merge $P/1"
run "updates a pull request that is behind main and does not merge it" "$P/1\tBEHIND\n" 0 \
  "$LIST|gh pr update-branch $P/1" "up to date"
run "says plainly when a branch has a conflict and touches nothing" "$P/1\tDIRTY\n" 0 "$LIST" "conflict"
run "skips a pull request whose state GitHub has not computed yet" "$P/1\tUNKNOWN\n" 0 "$LIST" "UNKNOWN"
run "skips a draft" "$P/1\tDRAFT\n" 0 "$LIST"
run "sweeps every release pull request" "$P/1\tCLEAN\n$P/2\tBEHIND\n" 0 \
  "$LIST|merge $P/1|gh pr update-branch $P/2"

FAKE_MERGE_RC=1 run "fails the job when the merge script refuses" "$P/1\tCLEAN\n" 1 "$LIST|merge $P/1"
FAKE_UPDATE_RC=1 run "fails the job when the branch update is refused" "$P/1\tBEHIND\n" 1 \
  "$LIST|gh pr update-branch $P/1" "update refused"
FAKE_MERGE_RC=1 run "keeps sweeping after one pull request fails" "$P/1\tCLEAN\n$P/2\tCLEAN\n" 1 \
  "$LIST|merge $P/1|merge $P/2"

[ "$failures" = 0 ] || { echo "$failures failed" >&2; exit 1; }
