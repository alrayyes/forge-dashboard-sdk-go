#!/usr/bin/env bash
# The coverage page is ReportGenerator's, not `go tool cover -html`'s, which
# opens on the first file with no total, a legend over its first line and no
# viewport tag. The action stays pinned to a commit and runs where the reports
# are assembled: the test job (pull requests too) and the pages-build job.
#
# coverage.xml names its source root /src (the path inside the Go image), which
# doesn't exist on the runner, so without `sourcedirs` every per-file page is a
# ~5 KB shell with no source lines. Pass the built coverage directory as $1 to
# also check that each per-file page carries its `lineAnalysis` rows.
set -euo pipefail

cd "$(dirname "$0")/.."
workflow=.github/workflows/ci.yml
failed=0
fail() {
  echo "FAIL: $1"
  failed=1
}

if grep -q 'go tool cover -html' scripts/build-reports.sh; then
  fail "scripts/build-reports.sh still writes the stock go tool cover page"
fi
steps=$(grep -cE 'uses: danielpalme/ReportGenerator-GitHub-Action@[0-9a-f]{40} # ' "$workflow" || true)
if [ "$steps" -ne 2 ]; then
  fail "$workflow: want 2 ReportGenerator-GitHub-Action steps pinned to a commit SHA (test and pages-build jobs), found $steps"
fi
html=$(grep -c 'reporttypes: Html_Light' "$workflow" || true)
if [ "$html" -ne 2 ]; then
  fail "$workflow: want 'reporttypes: Html_Light' in both steps, found $html"
fi
checks=$(grep -c "grep -q 'viewport'" "$workflow" || true)
if [ "$checks" -ne 2 ]; then
  fail "$workflow: want both steps followed by a check for the viewport tag, found $checks"
fi

sources=$(grep -c 'sourcedirs: ${{ github.workspace }}' "$workflow" || true)
if [ "$sources" -ne 2 ]; then
  fail "$workflow: want 'sourcedirs: \${{ github.workspace }}' in both steps, found $sources"
fi

if [ -n "${1:-}" ]; then
  pages=0
  for page in "$1"/*.html; do
    [ "$(basename "$page")" = index.html ] && continue
    pages=$((pages + 1))
    grep -q 'lineAnalysis' "$page" || fail "$page has no lineAnalysis source rows"
  done
  [ "$pages" -gt 0 ] || fail "$1 has no per-file pages"
fi

exit "$failed"
