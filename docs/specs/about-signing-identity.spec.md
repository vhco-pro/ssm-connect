---
status: planned
status_description: "Accepted by the owner after independent review; ready for task planning."
issue: null
goal: "About shows the signing identity of the running SSM Connect app when the platform exposes one."
covers:
  - SSMConnectKit/Sources/SSMConnectUI/
  - windows/src/SSMConnect.App/
  - linux/qml/About.qml
  - contracts/macos-parity.json
---

# Plan: Signing identity in About

Add a **Signed by** row to About on macOS, Windows and Linux.

## Context

### Owner summary

Show the signer of the copy the user is running. On macOS, that can be the Developer ID, an ad hoc signature or no signature. On Windows, use the running executable's Authenticode signature, not the installer's. Linux will explain that About does not check the package signature.

Opening About stays a local, read-only action. The owner chose to show a readable signer name even if the OS does not trust its certificate. If an update replaces the app on disk and About cannot match the signing data to the running copy, it shows `Signing identity unavailable`. An unsigned Apple Silicon build cannot launch, so the owner chose to test unsigned detection and row rendering without launching the fixture. The revised checks have not run. Stable macOS package proof is blocked until an authorized maintainer can build and notarize the ZIP separately from GitHub publication. Acceptance would authorize implementation through the feature loop, not release or deployment.

### Background

Users checking which copy they installed must leave About to inspect its signature. On this Mac, `codesign -dv --verbose=4 /Applications/SSMConnect.app` reported a Developer ID Application authority; the About view only includes system, architecture and license metadata in its detail rows. The manual check works for a developer with shell access. A single row makes the same fact accessible to users who open About to check their version, without introducing a trust or signing workflow.

## Scope

- Add one row to the native About window on macOS, Windows and Linux. Preserve the existing About content and actions.
- Do not change signing, notarization, installers, package verification or release workflows. Do not claim that a signer name means the build is trusted or notarized.

## Design

- macOS reads the signature retained by the kernel for the current process (`csops` with `CS_OPS_BLOB`). This is an undocumented interface: isolate it in the macOS adapter, use a bounded buffer, validate the embedded-signature structure and offsets, and treat failure or an unsupported result as unavailable. Decode only the CMS signer metadata from that blob with Security.framework, without evaluating trust. Identify ad hoc signing only from its code-signing flag. Never substitute a certificate read from the bundle path. The file-based lookup is for fixtures only and does not run from About.
- Windows reads the embedded Authenticode signing information of the running executable with native APIs. Show the signer name, `Unsigned` when there is no embedded signature, or `Signing identity unavailable` if the signature cannot be read. An MSI signer must not supply the executable's identity.
- Linux shows `Package signature not checked here`. About does not query repositories, keyrings or package-manager state.
- On macOS and Windows, readable signer metadata is enough to show the name, even if the OS does not trust the certificate. The row performs no trust verification, network request or child-process launch. Production macOS takes no artifact path and does not reopen the executable; only the separate macOS fixture reader accepts a path. Windows reads the file held by the backing-file lookup. A native read error other than a documented absence of signing data maps to `Signing identity unavailable`.
- Keep each lookup local and read-only, without invoking CLI tools from About. On macOS a replacement before or during inspection must not supply the signer: either the process-bound read returns the original signer, or the row shows `Signing identity unavailable`. On Windows, locate the mapped executable and pin the candidate file with a handle that excludes writes and deletion. Open a read-only data view of that handle and compare its base address with the main executable image base using `NtAreMappedFilesTheSame`. Decode only from the same data view after `STATUS_SUCCESS`; keep the view and handle until the read finishes. This native operation is not a documented Win32 contract. An absent export, unsupported result or failed comparison shows `Signing identity unavailable`. Neither the displayed path nor the MSI running-app guard can establish a match. Opening About again requires no repair or retry state.
- The [release workflow](../../.github/workflows/ci.yml) produces separate Developer ID and ad hoc macOS ZIPs, the Windows MSI, the Fedora RPM and the Ubuntu DEB for GitHub Releases. Stable release delivery also syncs the Homebrew cask and submits a WinGet manifest. Before merge, exercise each packaging path without running the publication steps. For the stable macOS ZIP, a maintainer with existing access to both the Developer ID identity and Apple notarization credentials runs the [release script](../../scripts/release.sh) with notarization enabled, then verifies the stapled ticket. Submission to Apple's notary service needs authorization and does not upload release assets to GitHub. No such run has been arranged, so this proof is blocked. A Developer ID signed fixture without notarization is evidence for the signer row only, not for the stable ZIP.

### Glossary

| Term | Meaning |
| --- | --- |
| Signed by | The About row for local app signer information, or the platform-specific explanation when that information is unavailable. The row does not establish trust. |

## Acceptance Criteria

- [ ] AC-01: macOS About shows the running app's readable signer regardless of certificate trust, or `Ad hoc signed` for an ad hoc build. The fixture lookup and row render `Unsigned` for an unsigned fixture without launching it. If the process-bound signer cannot be read, About shows `Signing identity unavailable`, never the signer of a replacement at the original path. The lookup is local and does not check trust or start a child process.
- [ ] AC-02: Windows About shows the running executable's readable embedded signer regardless of certificate trust, `Unsigned` when there is no embedded signature, and `Signing identity unavailable` for a native read error or a running-image mismatch. A catalog or installer signer cannot populate the row. The lookup is local and does not check trust or start a child process.
- [ ] AC-03: Linux About displays `Package signature not checked here`; the current About content and actions remain available on all three platforms.
- [ ] AC-04: The new About row is labeled `Signed by` on macOS, Windows and Linux.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | Open About on both rebuilt macOS ZIPs on macOS 14 (minimum supported) and on a current supported macOS version. Compare with `codesign -dv --verbose=4` and record exact runtime versions separately from package proof. Stable ZIP proof still requires `xcrun stapler validate`. Launch a disposable signed fixture, rename its bundle and put a differently signed build at the original path. Independently confirm both fixtures have the same running-architecture CodeDirectory hash and distinct expected display names. Repeat with replacement triggered between capture and decoding. When the original blob is readable, require the original name. Independently establish the name and untrusted status of a launchable test signature, then open About in that running fixture and require its exact name. Confirm `Unsigned` through the fixture parser and row for a stripped executable. Supply malformed blob data to the production parser and induce a separate failed process-bound read at the native adapter. Both must render `Signing identity unavailable` through production classification. |
| AC-02 | On Windows 11, install a rebuilt MSI and run the real image/data-view comparison without injected native results. Independently inspect the executable's PE certificate table and embedded PKCS#7 signer. Exercise a readable untrusted embedded signer on that host and a registered catalog with a different display name; use `signtool verify /pa /v <exe>` only to confirm trust status. Confirm Windows resolves the intended catalogs for the dual-signed and catalog-only fixtures. Require the exact embedded name on the dual-signed executable and `Unsigned` on the catalog-only executable. Compare two real data views, one opened on the running image file and another on a distinct file, against the same main image; require success and mismatch respectively. Supply a nonexistent file to the native adapter and malformed signature bytes to the production parser. The file mismatch and both errors must render `Signing identity unavailable` through production classification. A signed MSI with an unsigned executable must still show `Unsigned`. |
| AC-01, AC-02 | Inspect the production lookup call paths from the About row to the OS, including error paths. Fail the check if any reachable code calls a trust-evaluation, networking or process-launch API; the OS calls must only read local signing data. |
| AC-03 | Open About from both the release-path RPM and DEB and check the Linux row. On all three platforms verify that version, license, project link, release notes and connection states still work; on macOS also check System and Architecture. |
| AC-04 | In the native About checks on all three platforms, verify that the row caption reads exactly `Signed by`. |

## Tasks

None yet; written once the document is planned.

## Open Questions

None.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-16 | R-1 | spec | `8f41a2a4667bc6880da6006eea1a1c53bacf480a` | gpt-6.2-sol | procedural | Revised embedded-signer proof, visible-row checks and package coverage; owner chose to display readable signers regardless of certificate trust. |
| 2026-12-16 | R-2 | spec | `bf28ab1129d951ca580ddbc20c4fc6713aec084e` | gpt-6.2-sol | procedural | Owner kept the scope with a non-running unsigned fixture. Revised the native error checks, catalog coverage, local-only check and release paths. |
| 2026-12-16 | R-3 | spec | `5cf5b94aeccc5b999af0febb6702ca64bf20b323` | gpt-6.2-sol | procedural | Separated notarized package proof from signer fixtures and added proof for corrupt signature data and the row label. |
| 2026-12-16 | R-4 | spec | `fa40c9fe1a5c34e7849c5a50938c677adaa7b57e` | gpt-6.2-sol | procedural | Owner chose to show unavailable if the signer cannot be matched to the running copy. Added replacement and corrupt-signature checks and separated Windows fixture identity from trust. |
| 2026-12-16 | R-5 | spec | `240e05f141c2b47afefa85883e8c1643de67918c` | gpt-6.2-sol | procedural | Replaced the macOS hash match with a process-bound signature read. Added before-read and during-read replacement checks and a Windows mismatch check. |
| 2026-12-16 | R-6 | spec | `86628a6cf7a066993e531f991ee949bc92e16adf` | gpt-6.2-sol | procedural | No blocking findings. Clarified native entry points and strengthened fixture, catalog and macOS compatibility checks. |
| 2026-12-16 | R-7 | spec | `140e70ae049b5a21305394b7e09b4bb578b84a3c` | gpt-6.2-sol | procedural | No blocking findings. Named the Windows native image/file comparison and tightened trust and malformed-input checks. |
| 2026-12-16 | R-8 | spec | `f65e81c0ccbabdd7c73be486ac00a3ddd9618d0c` | gpt-6.2-sol | procedural | No blocking findings. Carry the two Windows verification recommendations into task planning without changing this reviewed baseline. |
| 2026-12-16 | R-8 | spec | `f65e81c0ccbabdd7c73be486ac00a3ddd9618d0c` | n/a | n/a | accepted by owner |

### R-1

```text
FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Test Plan / AC-02
EVIDENCE: AC-02 requires the embedded signer, but Microsoft documents that `Get-AuthenticodeSignature` returns the catalog signature when a file has both. The proof does not require the fixture to be free of catalog signing, so it can reject a correct embedded signer or accept a lookup that uses the catalog instead.
PROPOSAL: Use an embedded-only signature reader as the reference. Include a fixture with different embedded and catalog signers and require About to show the embedded signer.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan / AC-01, AC-02 and AC-03
EVIDENCE: The macOS unsigned case and Windows signed case can pass by calling the lookup without checking the About row. The AC-03 checklist also omits System and Architecture, which `SSMConnectKit/Sources/SSMConnectUI/AboutView.swift` already displays.
PROPOSAL: Assert the rendered row for the macOS unsigned result and for a running Windows build with a known embedded signer. Add System and Architecture to the macOS regression check.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / macOS and Windows lookups; Acceptance Criteria / AC-01 and AC-02; Test Plan / AC-01 and AC-02
EVIDENCE: The summary promises no trust verdict or certificate requirement, but the design does not say whether readable signer metadata must be shown when the certificate is not trusted. The proposed checks can pass if the implementation requires a trusted chain and reports a readable signer as unavailable.
PROPOSAL: State that signer display depends on readable signing metadata, not on passing a trust check. Add a Windows fixture with a readable embedded signer whose certificate is not trusted and assert that About still shows the signer.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Design; Test Plan; Sources
EVIDENCE: The pinned `conventions/delivery.md:104-110` requires the feature document to name affected artifacts and their build and publication paths, with release-path rebuilds before merge. The spec cites the macOS signing workflow, but names no real-path rebuilds and omits the Windows MSI and Linux DEB and RPM paths in `.github/workflows/ci.yml`.
PROPOSAL: Name the affected macOS ZIP, Windows MSI, and Linux DEB and RPM distribution paths. Add pre-merge checks on artifacts built by those paths without publishing them or changing release configuration.
```

### R-2

```text
FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary; Design / macOS; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revised AC-01 proof requires opening About in a build with no signature. `scripts/release.sh:89` builds for arm64, and Apple's [Platform Security guide](https://support.apple.com/guide/security/rosetta-2-on-a-mac-with-apple-silicon-secebb113be1/web) says native arm64 code cannot execute without a valid signature. An ad hoc signature lets the app run but does not exercise the unsigned case.
PROPOSAL: Test unsigned detection against a genuinely unsigned fixture without launching it, and verify that the result renders as `Unsigned`. Keep the running-app checks for launchable signing states and state this distinction in AC-01.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / Windows; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revision adds a catalog exclusion to AC-02, but the catalog fixture still has an embedded signature. An implementation that prefers the embedded signer and falls back to the catalog when there is no embedded signature would pass both that fixture and the separate signed-MSI check.
PROPOSAL: Add a catalog-only fixture. Confirm that Windows resolves its registered catalog and that the executable has no embedded signature, then open About and require `Unsigned`.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Scope; Design / macOS and Windows lookups; Acceptance Criteria / AC-01 and AC-02; Test Plan / AC-01 and AC-02
EVIDENCE: The revised tests check the signer text, but they do not establish that opening About performs no trust check, makes no network request and starts no CLI. A lookup could run a trust verifier, ignore its failure and still display every expected value, including the untrusted signer.
PROPOSAL: Make the local-only lookup boundary part of AC-01 and AC-02. Specify a check that fails if the About lookup invokes trust verification, makes a network request or starts a child process.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Design / release artifacts; Test Plan / AC-01 and AC-02; Sources
EVIDENCE: The revision names one macOS ZIP and stops at GitHub Releases. `.github/workflows/ci.yml:170-283` has distinct Developer ID and ad hoc ZIP paths, and the singular ZIP check can pass on the preview alone. `.github/workflows/ci.yml:302-307,398-435` and `README.md:408-412` also identify the downstream Homebrew cask sync and WinGet manifest submission, which the release-path paragraph omits.
PROPOSAL: Name both macOS ZIP variants and the Homebrew and WinGet publication paths. Require native About checks on both rebuilt ZIP variants, and identify how to use the protected signing path without publishing assets or submitting manifests.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Design / macOS and Windows lookups; Acceptance Criteria / AC-01 and AC-02; Test Plan / AC-01 and AC-02
EVIDENCE: Both revised proofs say to check that an error renders the unavailable label, but neither says where to induce the error. A test that supplies `unavailable` directly to the view would pass even if the native lookup incorrectly maps unreadable signing information to `Unsigned`.
PROPOSAL: Specify a reproducible read failure at or below each platform's native lookup boundary. Pass that result through the production classification and About row, and require `Signing identity unavailable`.
```

### R-3

```text
FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary; Design / release artifacts; Test Plan / AC-01
EVIDENCE: The revised plan names an authorized Mac with an existing Developer ID identity as the route to the stable ZIP. The release job also sets `SSM_CONNECT_NOTARIZE=1` (`.github/workflows/ci.yml:225-234`). `scripts/release.sh:47-55,158-194` requires separate Apple notary credentials, submits the app to Apple and staples the ticket before packaging. A Mac with only the stated signing identity cannot produce that ZIP. Turning off notarization yields a Developer ID fixture, not the stable release-path artifact required by `conventions/delivery.md:104-110`.
PROPOSAL: Identify who can run the pre-merge build with already-authorized signing and notarization access, and distinguish Apple notarization from release publication. If no such route is available, record the stable ZIP proof as blocked rather than counting a signing-only build.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / Windows lookup and native read errors; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revised AC-02 proof uses a nonexistent path for the error case. That checks failure to open the file, but it passes with a lookup that correctly reports a missing file and then treats every signature decoding failure on an existing executable as `Unsigned`. AC-02 requires an unreadable embedded signature to show `Signing identity unavailable`.
PROPOSAL: Keep the missing-path check and add an existing PE fixture with a present but undecodable embedded signature. Pass it through the same native lookup and About row, and require `Signing identity unavailable`.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Introduction; Scope; Acceptance Criteria / AC-01, AC-02 and AC-03; Test Plan / AC-01, AC-02 and AC-03
EVIDENCE: `docs/specs/about-signing-identity.spec.md:15` promises a `Signed by` row, but the criteria and proof at lines 43-56 check its values without requiring that label. A row with the wrong label can pass every check. The pinned `conventions/feature-documents.md:168-169` also requires new user-facing terms to appear in a glossary row and be held to it by a criterion.
PROPOSAL: Record `Signed by` in a glossary row and require that exact label in the native About checks on all three platforms.
```

### R-4

```text
FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / goal; Context / Owner summary; Design / macOS lookup, artifact path and upgrade behavior; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The spec promises the signer of the running copy but directs production to read its bundle path. Apple documents that `SecCodeCopySigningInformation` reads the signature on disk even when given a running code object. If the bundle at that path is replaced while the original process is still open, About can report the replacement's signer. The ZIP checks launch each copy separately, so both can pass without catching this.
PROPOSAL: Require the macOS lookup to confirm that the signing metadata belongs to the running process. If it cannot establish that match, show `Signing identity unavailable`. Test by replacing the bundle at the same path with a differently signed copy while the original is still running.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / Windows lookup and native read errors; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: Microsoft documents that `signtool verify /pa /v` evaluates trust. Its failure status does not distinguish an untrusted but readable embedded signature from a missing or malformed one. The revised proof does not specify an independent check for those fixture states, so a verifier failure alone cannot establish which branch About exercised.
PROPOSAL: Record the expected leaf signer from an independent embedded metadata read. Confirm separately that the unsigned fixture has no embedded signature and the malformed fixture has a certificate table whose signature data cannot be decoded. Use SignTool's trust result only to confirm that the readable test signer is untrusted.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design / macOS lookup and native read errors; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: Apple documents that `SecCodeCopySigningInformation` can fail or return partial data when signing data is corrupt. AC-01 checks a nonexistent path and a bundle with its signature removed, but neither reaches an existing bundle with unreadable signing data. A lookup that reports every signing-information read failure as `Unsigned` can still pass.
PROPOSAL: Add an existing macOS fixture with a present but unreadable signature. Run it through the production lookup and About row without launching it, and require `Signing identity unavailable`.
```

### R-5

```text
FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / goal; Context / Owner summary; Design / macOS lookup and running-copy match; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revised Design at line 40 uses a CodeDirectory hash match to tie the signer to the running copy. Apple's SDK `SecCode.h` describes the CodeDirectory hashes and the signer certificate and CMS data as separate fields. Two signatures over the same CodeDirectory can have different signer certificates. The replacement check at line 60 can use builds with different hashes, so it can pass even if the lookup reports the replacement's signer when the hashes match.
PROPOSAL: Require evidence that binds the signer metadata itself to the running copy and return `Signing identity unavailable` when that evidence is absent. Add a check with the same CodeDirectory hash for the running architecture and a different leaf signer.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / running-copy match; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revised Design at line 40 covers replacement during inspection, but line 60 replaces the bundle before opening About. A lookup that checks the original artifact, then reopens its path to read the signer, can pass that check and still report the wrong signer if an update lands between those steps.
PROPOSAL: Add a deterministic check that replaces the bundle after the identity check but before the signer read. Require the row never to show the replacement's signer.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter / goal; Context / Owner summary; Design / Windows lookup and running-copy match; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revised Design at line 40 requires all disk-based results to belong to the running process, but AC-02 and its proof never exercise a mismatch. A Windows lookup that only opens the current executable path can pass every listed check. `packaging/windows/Package.wxs:109-130` guards normal MSI installs against a running shell, but the spec does not say whether that guard is the intended boundary or how the lookup handles a mismatch outside that path.
PROPOSAL: State the Windows rule for an executable that cannot be matched to the running process. Exercise it through the production lookup and row, using a controlled mismatch at the native boundary if a live replacement is not possible on the test host.
```

### R-6

```text
FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / macOS lookup, shared artifact path and running-copy match; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revision makes the macOS disk lookup fixture-only at line 36, but line 39 still says production supplies the running bundle path. That leaves two competing instructions for the production entry point. Reading the bundle at that path can return the signer of a replacement instead of the running process.
PROPOSAL: State that production macOS lookup takes no artifact path and never opens the executable for signer metadata. Describe the path-based macOS fixture reader and the Windows backing-file lookup separately.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / macOS lookup and running-copy match; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revised replacement proof compares leaf certificates, but About displays a name. Two distinct certificates can display the same name, so the test can pass while About shows the replacement's signer. It also accepts `Signing identity unavailable` without checking that the process-bound read failed.
PROPOSAL: Use fixtures with distinct expected About names and the same running-architecture CodeDirectory hash. Require the original name when the captured blob is readable, and test the unavailable result separately with a controlled read failure.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / shared signer rule; Acceptance Criteria / AC-01; Test Plan / AC-01
EVIDENCE: The revised proof says to exercise the parser and row with an untrusted signer, but gives no expected value for that case and does not require it to reach the running-process lookup. The other positive tests can pass even if the production path rejects readable untrusted signer metadata.
PROPOSAL: Independently establish the fixture's signer name and untrusted status, then open About in that running fixture and require the exact name.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Design / Windows running-copy match; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The new Windows mismatch check does not require the mapped image and held file to have the same reported path, or require the production comparison to detect the mismatch. A path-only comparison can pass a test that supplies different paths.
PROPOSAL: Exercise the production comparison with two distinct backing files and identical reported path strings. Inject the native observations if live replacement is unavailable, rather than injecting the final mismatch result.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Design / macOS lookup; Acceptance Criteria / AC-01; Test Plan / AC-01; Sources / XNU process signature read
EVIDENCE: The new lookup depends on an undocumented interface, and the source note reports a probe on just one Mac. `project.yml:35` supports macOS 14, but both ZIPs are built on macOS 26 (`.github/workflows/ci.yml:175,262`) and the revised proof names no runtime version. Both checks could pass on macOS 26 while ordinary signed builds show unavailable on macOS 14.
PROPOSAL: Run the signer and ad hoc checks on the oldest supported macOS version as well as a current version. Record the runtime versions and results separately from ZIP build and notarization proof.

FINDING: F-06
KIND: factual
SEVERITY: should-fix
WHERE: Design / Windows lookup; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revision drops the requirement to confirm that Windows resolves the registered catalog for the catalog-only fixture. Inspecting the PE certificate table proves the executable has no embedded signature, but not that a catalog lookup would find one. A broken catalog fallback can therefore pass if registration or membership is wrong.
PROPOSAL: Independently confirm that Windows finds the intended registered catalog for each catalog fixture before opening About. Then require the embedded name for the dual-signed fixture and `Unsigned` for the catalog-only fixture.
```

### R-7

```text
FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Frontmatter / goal; Context / Owner summary; Design / Windows backing-file lookup; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revised design requires evidence that ties the held file to the running image. Microsoft's `GetMappedFileNameW` returns a name, and `GetFileInformationByHandleEx(FileIdInfo)` identifies the file behind a handle. Neither establishes that a handle opened from the reported name backs the running image. The revised mismatch test injects both identities, so it can pass without proving that the production lookup can obtain that evidence on Windows 11.
PROPOSAL: Name the native operation that binds the held file to the mapped image and require a native positive check on the installed executable without injected identity data. If that operation cannot establish a match on supported Windows, bring the scope decision back to the owner.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / Windows lookup and shared signer rule; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revised AC-02 proof says to use SignTool only for trust, but does not require the embedded signer to be untrusted or to have a display name different from the registered catalog signer. A lookup that suppresses untrusted names, or prefers the catalog when both names match, can pass the specified checks.
PROPOSAL: Require the running executable's readable embedded signer to be untrusted on the test host and the registered catalog signer to have a distinct display name. Check that About shows the exact embedded name.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design / native read errors; Acceptance Criteria / AC-01 and AC-02; Test Plan / AC-01 and AC-02
EVIDENCE: The revised AC-02 row drops the instruction to exercise the missing-file and malformed-signature cases through the production lookup and row. The revised AC-01 corruption check also leaves the injection point unspecified. A test that feeds `unavailable` directly to the view can pass while production treats malformed signing data as `Unsigned`.
PROPOSAL: Feed malformed signature bytes to the production parser and induce read failures at the native boundary. Require both cases to pass through production classification and render `Signing identity unavailable` in About.
```

### R-8

```text
FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary; Design / Windows backing-file lookup; Acceptance Criteria / AC-02; Test Plan / AC-02
EVIDENCE: The revised AC-02 proof replaces the identical-path fixture with two real views whose files may have different paths. A standalone native comparison can pass while About still accepts a replacement at the original path or reopens the path after comparing the correct view.
PROPOSAL: Keep the real native comparison and drive its mismatch through the production About lookup. Give the candidate and running image the same reported path, assert that the mismatched view is never decoded, and require `Signing identity unavailable` in the row.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / Windows backing-file lookup; Acceptance Criteria / AC-02; Test Plan / AC-02; Sources / Native mapped-file comparison
EVIDENCE: The revised proof allows any Windows 11 release and checks the rebuilt MSI's native comparison without specifying the installed app's displayed result. `packaging/windows/Package.wxs:49-54` sets Windows 11 24H2 x64 as the minimum release target, and `packaging/windows/Build-Release.ps1:21` states that the release is unsigned. The checks could pass on a newer host while ordinary installations on 24H2 show unavailable instead of `Unsigned`.
PROPOSAL: On Windows 11 24H2 x64 and a current supported Windows release, open About in the unmodified MSI-installed app and require `Unsigned`. Record the OS builds and keep the signed fixture results separate.
```

## Sources

- [macOS About view](../../SSMConnectKit/Sources/SSMConnectUI/AboutView.swift): current system, architecture and license rows.
- [Windows About window](../../windows/src/SSMConnect.App/Shell/ParityWindows.cs): current Windows About layout.
- [Linux About window](../../linux/qml/About.qml): current Linux About layout.
- [Release workflow](../../.github/workflows/ci.yml): Developer ID signing and notarization are release steps, separate from About.
- [XNU process signature read](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_cs.c): the kernel gets the signature blob from the process's text vnode and executable slice. A local `csops` probe against the running SSM Connect 0.10.2 process returned a 9,035-byte embedded CMS slot; this shows feasibility on the current Mac, not support across OS versions.
- [Native mapped-file comparison](https://ntdoc.m417z.com/ntaremappedfilesthesame): describes the Windows image-view/data-view comparison used in the proposed design. Implementation must verify it on Windows 11 with the actual installed executable.
