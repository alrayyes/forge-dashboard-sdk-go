#!/usr/bin/env bash
# Gives every open release pull request another chance to merge.
#
# release-auto-merge.yml arms GitHub auto-merge once, when the pull request
# opens. Auto-merge then waits for a check or status to change, and now and
# then it never wakes: #677 sat open for 2h20m with every required check
# green. This sweep runs on a schedule and after CI finishes, so a stalled
# pull request gets picked up on the next pass instead of waiting for a human.
#
# Per open pull request from release-please's branch:
#   BEHIND   main moved and `strict` wants the branch current: bring it up to
#            date. The push reruns the checks, and a later sweep merges it.
#   DIRTY    a merge conflict. Nothing to do here; say so.
#   UNKNOWN  GitHub hasn't computed the state yet. Next sweep.
#   DRAFT    not ready. Leave it.
#   others   hand it to merge-pr.sh, which merges only when
#            `gh pr checks --required` passes and otherwise re-arms
#            auto-merge. This script never merges anything itself.
#
# It runs with RELEASE_TOKEN, so the merge and the branch update count as a
# real identity: release.yml fires on the push to main and the checks rerun
# on the updated branch (a GITHUB_TOKEN push does neither).
set -euo pipefail

: "${RELEASE_AUTHOR:?RELEASE_AUTHOR is required}"
BRANCH=${RELEASE_BRANCH:-release-please--branches--main}
MERGE_SCRIPT=${MERGE_SCRIPT:-./scripts/merge-pr.sh}

failed=0

# --head matches the branch name alone, and a fork can open a pull request
# from a branch with the same name. The sweep holds RELEASE_TOKEN, so only a
# same-repo pull request by the release author is ever touched.
filter='.[] | select(.isCrossRepository == false and .author.login == env.RELEASE_AUTHOR)'
filter+=' | [.url, .mergeStateStatus] | @tsv'
prs=$(gh pr list --head "$BRANCH" --state open \
  --json url,mergeStateStatus,isCrossRepository,author --jq "$filter")

while IFS=$'\t' read -r url state; do
  [ -n "$url" ] || continue
  case "$state" in
    BEHIND)
      echo "$url is behind main, bringing the branch up to date"
      if ! out=$(gh pr update-branch "$url" 2>&1); then
        echo "$out" >&2
        failed=1
      fi
      ;;
    DIRTY)
      echo "$url has a merge conflict; release-please has to rebuild the branch"
      ;;
    UNKNOWN | DRAFT)
      echo "$url is $state, leaving it for the next sweep"
      ;;
    *)
      echo "$url is $state, handing it to the merge script"
      PR_URL=$url "$MERGE_SCRIPT" || failed=1
      ;;
  esac
done <<<"$prs"

exit "$failed"
