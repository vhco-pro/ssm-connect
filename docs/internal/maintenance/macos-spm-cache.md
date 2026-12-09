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
- `bash scripts/release/test-release-assets.sh` passes all 40 macOS-compatible checks (all CI-graph and release-asset checks; the 2 prerelease package-version checks at lines 172-173 invoke `packaging/linux/build-packages.sh:31`, whose `${version/-/\~}` parameter expansion requires Bash 4+ on `ubuntu-24.04` in CI rather than macOS `/bin/bash` 3.2.57).

## Evidence

Observed failure on `main`:
- [CI run 47990923280](https://github.com/vhco-pro/ssm-connect/actions/runs/47990923280) (`v0.10.0`) and [CI run 48144232916](https://github.com/vhco-pro/ssm-connect/actions/runs/48144232916) (`v0.10.1`) both failed in `macOS signed release` with `xcodebuild` exit code 74: `Couldn't check out revision 'a2bfbce1e81b25c497111762e8082d1062c9cee0'` (`jpsim/Yams` 6.3.0 in `SSMConnectKit/Package.resolved`).
- `scripts/release.sh` runs `xcodebuild` with `-skipPackageUpdates -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile` and `-clonedSourcePackagesDirPath SSMConnectKit/.build`. When `Package.resolved` changed, `actions/cache` fell back via `restore-keys` to an older `~/Library/Caches/org.swift.swiftpm` mirror that lacked the new `Yams` commit, and `-skipPackageUpdates` stopped `xcodebuild` from fetching it.
- No local failing regression test reproduces GitHub Actions cache fallback offline; the failure was observed directly in the two GitHub Actions runs above.

Observed baseline and post-change checks at `9d22ef6be30034628f5ef52292182f2438375271` (working tree before commit):
- `python3 -c "import yaml, json; print(json.dumps(yaml.safe_load(open('.github/workflows/ci.yml'))))" | python3 scripts/release/check-ci-graph.py`: exited 0 (`CI_GRAPH_OK`).
- `bash scripts/release/test-release-assets.sh`: 40 of 42 checks passed (all CI-graph and release-asset checks); 2 prerelease package-version checks failed locally on macOS because `/bin/bash` 3.2.57 expands `${version/-/\~}` in `packaging/linux/build-packages.sh:31` with a literal backslash (`0.0.0\~t28.7`), whereas `ubuntu-24.04` in CI runs Bash 4+.
- Live GitHub Actions execution on `macos-26` is unrun locally and will be observed when CI runs on the pushed branch/PR.

## Reviews

### R-1

Target: `adf605ac472f37b8c51b579bd64f448556608edc`
Model: unknown (model identity explicitly not attested)
Isolation: procedural (independent read-only subagent)

```text
FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: docs/internal/maintenance/macos-spm-cache.md (Definition: Required checks; Evidence)
EVIDENCE: docs/internal/maintenance/macos-spm-cache.md:20 and :31 claim that two checks in scripts/release/test-release-assets.sh fail on macOS because dpkg and rpmdev-vercmp are not installed, and report 39 passed plus 2 failed (41 total). At adf605ac472f37b8c51b579bd64f448556608edc, scripts/release/test-release-assets.sh never invokes dpkg or rpmdev-vercmp and contains 42 check assertions; lines 172-173 invoke packaging/linux/build-packages.sh:31 (`package_version="${version/-/\~}"`), which expands to `0.0.0\~t28.7` under macOS /bin/bash 3.2.57 instead of `0.0.0~t28.7` (Bash 4+ on ubuntu-24.04).
PROPOSAL: Update Required checks and Evidence in docs/internal/maintenance/macos-spm-cache.md to state the actual failure cause (Bash 3.2 tilde escaping in packaging/linux/build-packages.sh:31 when run on macOS) and the actual pass/fail count out of 42 checks, then commit and re-review.
```

### R-2

Target: `a017e1386707d2a7d81e06e565cc76d7a1a4f636`
Model: unknown (model identity explicitly not attested)
Isolation: procedural (independent read-only subagent)

```text
NO FINDINGS
```

## State

locally complete: required local checks passed and independent maintenance review R-2 returned NO FINDINGS on `a017e1386707d2a7d81e06e565cc76d7a1a4f636`. Ready for owner push/PR approval and live `macos-26` CI verification.
