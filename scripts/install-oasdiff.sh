#!/usr/bin/env bash
# Installs the pinned oasdiff release into DIR (default /usr/local/bin),
# checking its sha256. Shared by regenerate.yml and classify-spec.test.sh so
# the version and checksum live in one place.
set -euo pipefail
dir="${1:-/usr/local/bin}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/oasdiff.tar.gz" \
  https://github.com/oasdiff/oasdiff/releases/download/v1.32.1/oasdiff_1.32.1_linux_amd64.tar.gz
echo "7c8939fc49b75ee11fec66a5b83b37a2fca6aee109fed85013b1ba2ac2a1ee7f  $tmp/oasdiff.tar.gz" | sha256sum -c -
tar -xzf "$tmp/oasdiff.tar.gz" -C "$dir" oasdiff
chmod +x "$dir/oasdiff"
