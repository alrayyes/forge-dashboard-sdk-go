# Contributing

## Requirements

- Docker. Every Go command here runs inside a pinned `golang:1.27.2-bookworm`
  or `golangci/golangci-lint:v2.14.0` image (`scripts/go-docker.sh`,
  `scripts/golangci-lint-docker.sh`) rather than whatever Go your host
  package manager has — see the "why" in the comments at the top of each
  script.
- [lefthook](https://github.com/evilmartians/lefthook) and
  [bun](https://bun.sh) (for commitlint). `bun install` then
  `lefthook install` once, after cloning.
- gitleaks needs nothing installed beyond that Docker: the hooks run it from the
  image pinned in `.github/workflows/gitleaks.yml` through `scripts/hook-tool.sh`,
  and the hook fails if Docker is missing. It scans for secrets in the
  `pre-commit` and `pre-push` hooks and in the `gitleaks` workflow in CI, with the
  rules extended from the upstream defaults in `.gitleaks.toml`.

## Building and testing

```sh
./scripts/go-docker.sh go build ./...
./scripts/go-docker.sh go test -race ./...
./scripts/golangci-lint-docker.sh run ./...
./scripts/go-docker.sh sh -c "go run golang.org/x/vuln/cmd/govulncheck@v1.8.0 ./..."
```

`lefthook run pre-push` runs the same set (plus `go mod tidy -diff` and a
gitleaks scan of the whole history) except `govulncheck`, which would fail every push the day an advisory lands on `main`.
Run that one by hand; CI owns the gate.

`scripts/build-reports.sh` turns `coverage.out` and `junit.xml` into the
published report layout; `scripts/build-reports.test.sh` checks it and runs
in the `test` job. The `pages-deploy` job in `ci.yml` publishes the result
on a push to `main`, after every required job is green. It needs GitHub
Pages set to the "GitHub Actions" source in the repo's settings.

## Regenerating the client

`internal/genclient/client.gen.go` is generated from `openapi/openapi.yaml`
by [oapi-codegen](https://github.com/oapi-codegen/oapi-codegen) — never hand-edit
it. The spec itself is pinned to a commit of
[alrayyes/forge-dashboard](https://github.com/alrayyes/forge-dashboard)
recorded in `openapi/SPEC_COMMIT`; `.github/workflows/regenerate.yml` bumps
that pin whenever forge-dashboard's own CI reports its spec changed (a
`repository_dispatch` sent on merge to its main), or weekly as a fallback
if that dispatch is ever missed. To do it by hand:

```sh
./hack/fetch-spec.sh
./hack/generate.sh
```

`hack/generate.sh` runs the spec through `hack/inline-refs` before
oapi-codegen. forge-dashboard's `BoardFacts` takes each property from
`Dashboard` with a `$ref` such as `#/components/schemas/Dashboard/properties/forges`,
and oapi-codegen can't follow a ref that points inside a schema. The step
replaces each one with a copy of its target (logic in `internal/specinline`),
so `BoardFacts` gets a typed field per property. `openapi/openapi.yaml` itself
stays the unmodified upstream file.

Diff `openapi/openapi.yaml` (not the generated Go) to decide whether a
change needs a major, minor or patch bump — `rules/sdk-generation.md`'s
"Versioning tracks the contract, not the commits". `.github/workflows/
regenerate.yml` already does this automatically with `oasdiff`, picking
`feat`/`fix` and adding a `BREAKING CHANGE:` footer as needed; a manual
regeneration should classify the diff the same way before writing the
commit message by hand.

## Repo secrets

Two repo secrets are set; a job that needs one fails if it goes missing or
expires:

- `RELEASE_TOKEN` — a real-identity PAT `.github/workflows/release.yml`
  and `regenerate.yml` need (a `GITHUB_TOKEN`-authored PR can't self-merge
  and its checks can come back empty — see either workflow's own comment).
- `CODECOV_TOKEN` — kept out of the required `test` job specifically so
  a missing or expired token can't block every merge (`ci.yml`'s own comment).

## Commits and releases

Commit messages follow [Conventional
Commits](https://www.conventionalcommits.org/), linted by commitlint on
`commit-msg`. Merging to `main` is what
[release-please](https://github.com/googleapis/release-please) reads to
keep an open release pull request with the next version and changelog;
merging that pull request tags the release. There's no separate build step
— a tagged commit is what `go get` resolves.

The release pull request merges itself. `release-auto-merge.yml` arms GitHub
auto-merge when it opens. Auto-merge sometimes never fires, so
`release-sweep.yml` runs `scripts/sweep-release-prs.sh` every 10 minutes and
after CI finishes. It merges a release pull request whose required checks
are green, brings one that fell behind `main` up to date so its checks rerun,
and never merges past a pending or failing required check.

## Branching

Every change lands through a pull request; nothing is pushed straight to
`main`.

## Dependency advisories

Two jobs share the work, both through
[advisory-scan](https://github.com/alrayyes/advisory-scan). The `audit` job in
`ci.yml` runs `govulncheck` on a pull request and on its base, and fails only on
advisories the pull request adds, so an advisory published overnight doesn't
turn unrelated pull requests red. It runs when a Go file, manifest or lockfile
changes, and on every push to `main`. `advisory-scan.yml` audits `main`
daily, on every push that changes a manifest or lockfile, and on demand, and
keeps one open issue titled "Dependency advisories" listing what it finds. It
closes that issue when the audit is clean. There's no ignore list: an advisory
with no fix stays in that issue until one ships.
