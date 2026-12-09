# Maintenance: Fix macOS SwiftPM cache fallback in CI

## Definition

Outcome: Stop `macOS signed release` (and `macOS preview`) from failing with `xcodebuild` exit code 74 after `SSMConnectKit/Package.resolved` updates.
Preserved contract: `.github/workflows/ci.yml` keeps the existing job graph, permissions, signing environment, release gates, and `scripts/release.sh` locked-resolution flags (`-skipPackageUpdates -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile`).
Task base: `9d22ef6be30034628f5ef52292182f2438375271`
Affected paths:
- `.github/workflows/ci.yml`
- `docs/internal/maintenance/macos-spm-cache.md`
Verification inputs:
- `.github/workflows/ci.yml`
- `scripts/release.sh`
- `scripts/release/check-ci-graph.py`
- `scripts/release/test-release-assets.sh`
- `SSMConnectKit/Package.resolved`
Proposed change: Remove `restore-keys` from the `&cache_macos_build` anchor in `.github/workflows/ci.yml`, bump the key prefix to `spm-v2-`, and cache `SSMConnectKit/.build` alongside `~/Library/Caches/org.swift.swiftpm` to match `-clonedSourcePackagesDirPath SSMConnectKit/.build` in `scripts/release.sh`.
Required checks:
- `python3 -c "import yaml, json; print(json.dumps(yaml.safe_load(open('.github/workflows/ci.yml'))))" | python3 scripts/release/check-ci-graph.py` exits 0.
- `bash scripts/release/test-release-assets.sh` passes all CI-graph and release-asset checks (the two Linux `dpkg`/`rpmdev-vercmp` version-sorting cases require Linux tools and run on `ubuntu-24.04` in CI).

## Evidence

Observed failure on `main`:
- [CI run 47990923280](https://github.com/vhco-pro/ssm-connect/actions/runs/47990923280) (`v0.10.0`) and [CI run 48144232916](https://github.com/vhco-pro/ssm-connect/actions/runs/48144232916) (`v0.10.1`) both failed in `macOS signed release` with `xcodebuild` exit code 74: `Couldn't check out revision 'a2bfbce1e81b25c497111762e8082d1062c9cee0'` (`jpsim/Yams` 6.3.0 in `SSMConnectKit/Package.resolved`).
- `scripts/release.sh` runs `xcodebuild` with `-skipPackageUpdates -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile` and `-clonedSourcePackagesDirPath SSMConnectKit/.build`. When `Package.resolved` changed, `actions/cache` fell back via `restore-keys` to an older `~/Library/Caches/org.swift.swiftpm` mirror that lacked the new `Yams` commit, and `-skipPackageUpdates` stopped `xcodebuild` from fetching it.
- No local failing regression test reproduces GitHub Actions cache fallback offline; the failure was observed directly in the two GitHub Actions runs above.

Observed baseline and post-change checks at `9d22ef6be30034628f5ef52292182f2438375271` (working tree before commit):
- `python3 -c "import yaml, json; print(json.dumps(yaml.safe_load(open('.github/workflows/ci.yml'))))" | python3 scripts/release/check-ci-graph.py`: exited 0 (`CI_GRAPH_OK`).
- `bash scripts/release/test-release-assets.sh`: 39 checks passed (all CI-graph and release-asset checks); 2 Linux package version-sorting checks failed locally on macOS because `dpkg` and `rpmdev-vercmp` are not installed on macOS.
- Live GitHub Actions execution on `macos-26` is unrun locally and will be observed when CI runs on the pushed branch/PR.

## Reviews

### R-1

Pending independent maintenance review.

## State

review pending: committed fix awaiting independent maintenance review.
