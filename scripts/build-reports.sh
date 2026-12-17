#!/usr/bin/env bash
# Assembles the test and coverage reports the CI `pages-deploy` job publishes
# at apis.ryankes.eu/forge-dashboard-sdk-go/reports/.
#
# Inputs, in the working directory: coverage.out (go test -coverprofile) and
# junit.xml (gotestsum --junitfile). Output: <dest>/reports/, ready to upload
# as the Pages artifact. A project site is already served under /<repo>/, so
# <dest> is the artifact root and carries no repo-name prefix of its own.
set -euo pipefail

dest="${1:?usage: build-reports.sh <dest-dir>}"
reports="$dest/reports"

mkdir -p "$reports/tests" "$reports/coverage"

cp junit.xml "$reports/tests/junit.xml"
cp coverage.out "$reports/coverage/coverage.out"

# Cobertura XML comes from the pinned Go image, like every other Go command
# here, so the host needs only Docker. The coverage page (coverage/index.html)
# is not built here: the ReportGenerator step in ci.yml writes it beside
# coverage.xml after this script runs. Its link on the reports index points at
# coverage/ either way.
./scripts/go-docker.sh sh -c "
  go run github.com/boumenot/gocover-cobertura@v1.4.0 < coverage.out > coverage.xml
"
mv coverage.xml "$reports/coverage/coverage.xml"

cat > "$reports/tests/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Test results</title></head>
<body><main><h1>Test results</h1>
<ul><li><a href="junit.xml">junit.xml</a> (JUnit XML from gotestsum)</li></ul>
<p><a href="../">All reports</a></p></main></body>
</html>
HTML

cat > "$reports/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>forge-dashboard-sdk-go reports</title></head>
<body><main><h1>forge-dashboard-sdk-go reports</h1>
<ul>
<li><a href="tests/">Test results</a> (JUnit XML)</li>
<li><a href="coverage/">Coverage</a> (<a href="coverage/coverage.xml">Cobertura XML</a>, <a href="coverage/coverage.out">Go profile</a>)</li>
</ul></main></body>
</html>
HTML
