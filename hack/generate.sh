#!/usr/bin/env bash
# Regenerates internal/genclient/client.gen.go from openapi/openapi.yaml.
# The spec is first run through internal/inline-refs: oapi-codegen can't follow a
# $ref that points inside a schema ("#/components/schemas/X/properties/y"),
# which forge-dashboard's BoardFacts is built from. The inlined copy lives in
# the container's /tmp only, so the committed spec stays the pinned upstream
# file that Prism and the freshness check read.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
./scripts/go-docker.sh sh -c \
  "go run ./internal/inline-refs openapi/openapi.yaml /tmp/openapi.inlined.yaml &&
   go run github.com/oapi-codegen/oapi-codegen/v2/cmd/oapi-codegen@v2.8.0 \
     -generate types,client -package genclient \
     -o internal/genclient/client.gen.go /tmp/openapi.inlined.yaml"
