#!/usr/bin/env bash
# Checks scripts/sweep-release-prs.sh against a fake `gh` and a stub merge
# script, so the choice per release pull request (merge, bring up to date,
# leave alone) is tested without GitHub. Run from the repo root.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# A fake gh: `pr list` runs the --jq filter it is given over the JSON in
# $FAKE_JSON, as the real one does, so the filter itself is under test.
# `pr update-branch` exits $FAKE_UPDATE_RC. Every call is logged.
cat >"$tmp/gh" <<'GH'
#!/usr/bin/env bash
# The filter itself is not logged: what it selects is pinned by the cases
# below, not by its spelling.
args=$*
args=${args%%--jq*}
[ "$args" = "$*" ] || args="$args--jq <filter>"
echo "gh $args" >>"$FAKE_LOG"
case "$1 $2" in
  "pr list")
    while [ $# -gt 0 ]; do
      [ "$1" = --jq ] && { printf '%s' "$FAKE_JSON" | jq -r "$2"; break; }
      shift
    done ;;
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
  output=$(PATH="$tmp:$PATH" GH_TOKEN=secret-token FAKE_LOG="$tmp/log" FAKE_JSON=$list \
    RELEASE_AUTHOR=owner MERGE_SCRIPT="$tmp/merge" ./scripts/sweep-release-prs.sh 2>&1) || rc=$?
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

LIST="gh pr list --head release-please--branches--main --state open"
LIST="$LIST --json url,mergeStateStatus,isCrossRepository,author --jq <filter>"

# pr <number> <state> [author] [cross-repo]: one entry of `gh pr list --json`.
pr() {
  printf '{"url":"%s/%s","mergeStateStatus":"%s","isCrossRepository":%s,"author":{"login":"%s"}}' \
    "$P" "$1" "$2" "${4:-false}" "${3:-owner}"
}

run "does nothing when no release pull request is open" "[]" 0 "$LIST"
run "hands a clean pull request to the merge script" "[$(pr 1 CLEAN)]" 0 "$LIST|merge $P/1"
run "hands an unstable one over (only a non-required check is red)" "[$(pr 1 UNSTABLE)]" 0 \
  "$LIST|merge $P/1"
run "hands a blocked one over so the merge script re-arms or refuses" "[$(pr 1 BLOCKED)]" 0 \
  "$LIST|merge $P/1"
run "updates a pull request that is behind main and does not merge it" "[$(pr 1 BEHIND)]" 0 \
  "$LIST|gh pr update-branch $P/1" "up to date"
run "says plainly when a branch has a conflict and touches nothing" "[$(pr 1 DIRTY)]" 0 "$LIST" \
  "conflict"
run "skips a pull request whose state GitHub has not computed yet" "[$(pr 1 UNKNOWN)]" 0 "$LIST" \
  "UNKNOWN"
run "skips a draft" "[$(pr 1 DRAFT)]" 0 "$LIST"
run "sweeps every release pull request" "[$(pr 1 CLEAN),$(pr 2 BEHIND)]" 0 \
  "$LIST|merge $P/1|gh pr update-branch $P/2"
run "never touches a pull request from a fork with the release branch name" \
  "[$(pr 1 CLEAN owner true),$(pr 2 BEHIND owner true)]" 0 "$LIST"
run "never touches a pull request opened by someone else" \
  "[$(pr 1 CLEAN stranger),$(pr 2 BEHIND stranger)]" 0 "$LIST"
run "never touches a pull request whose cross-repo flag is missing" \
  "[$(pr 1 CLEAN owner null),$(pr 2 BEHIND owner null)]" 0 "$LIST"
run "never touches an author whose login only starts with the release author" \
  "[$(pr 1 CLEAN owner-bot),$(pr 2 BEHIND owner-bot)]" 0 "$LIST"
run "never touches an author whose login differs in case" \
  "[$(pr 1 CLEAN OWNER),$(pr 2 BEHIND Owner)]" 0 "$LIST"
run "sweeps the genuine pull request and skips the impostors" \
  "[$(pr 1 CLEAN owner true),$(pr 2 CLEAN stranger),$(pr 3 CLEAN)]" 0 "$LIST|merge $P/3"

FAKE_MERGE_RC=1 run "fails the job when the merge script refuses" "[$(pr 1 CLEAN)]" 1 "$LIST|merge $P/1"
FAKE_UPDATE_RC=1 run "fails the job when the branch update is refused" "[$(pr 1 BEHIND)]" 1 \
  "$LIST|gh pr update-branch $P/1" "update refused"
FAKE_MERGE_RC=1 run "keeps sweeping after one pull request fails" "[$(pr 1 CLEAN),$(pr 2 CLEAN)]" 1 \
  "$LIST|merge $P/1|merge $P/2"

[ "$failures" = 0 ] || { echo "$failures failed" >&2; exit 1; }
