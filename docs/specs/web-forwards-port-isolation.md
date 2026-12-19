---
status: in-progress
status_description: "Claimed on feat/web-forwards-port-isolation on 2026-12-19; implementing T1 to T4."
issue: https://github.com/vhco-pro/ssm-connect/issues/60
branch: feat/web-forwards-port-isolation
goal: "A busy local forward port degrades only that named forward and reports the port conflict, while SOCKS and every other available web forward still start and serve traffic."
covers:
  - SSMConnectKit/Sources/SSMConnectDomain/
  - SSMConnectKit/Sources/SSMConnectWorkflow/
  - SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift
  - SSMConnectKit/Sources/SSMConnectMacOS/PluginProcess.swift
  - SSMConnectKit/Sources/SSMConnectMacOS/SSHTunnel.swift
  - SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift
  - SSMConnectKit/Sources/SSMConnectHelperCore/
  - windows/src/SSMConnect.App/Shell/TrayMenu.cs
  - linux/src/tray.cpp
  - SSMConnectKit/Tests/SSMConnectWorkflowTests/
  - SSMConnectKit/Tests/SSMConnectHelperTests/
  - SSMConnectKit/Tests/SSMConnectKitTests/
  - windows/tests/SSMConnect.App.Tests/
  - linux/tests/
---

# Plan: Isolate busy local forward ports from SOCKS and other web forwards

Keep SOCKS and healthy local forwards running when one local forward port is already in use, and report the unavailable forward by name and port.

## Context

### Owner summary

When any local forward port in a profile is already bound by another process, such as VS Code Remote-SSH auto-forwarding a dev server port, the entire web forwards tunnel fails and SOCKS never comes up. That breaks every routed browser site even though only one local forward port collided.

This feature isolates port collisions:

- Right after validating the profile configuration and before authenticating or starting a workstation, the workflow probes each configured local forward port and the SOCKS port on `127.0.0.1` using TCP connect (matching existing port checks in `SystemPortProbe` and `ProcessSSHTunnel`). Any busy local forward is recorded as unavailable with its name, port and owning process name when the platform can read it without elevation.
- The SSH command omits busy local forwards so SOCKS (`-D`) and all free local forwards (`-L`) still bind and serve traffic.
- Unavailable forwards are exposed in `WebForwardsStateMachine`, in `HelperRuntime.details()` under `"web.unavailableForwards"`, and as disabled/unavailable items in the macOS, Windows and Linux tray menus; `openForward` refuses to open an unavailable forward so users are never routed to the colliding process.
- A SOCKS port collision still fails web forwards immediately with a clear port-in-use error before any AWS call, because the PAC file routes browser traffic through SOCKS.
- Unavailable forwards are rechecked on the next reconnect or explicit retry without background polling or mid-session SSH restarts (Q1: A, decided 2026-12-19).

No live AWS, browser or OS elevation is required. Existing single-process SSH transport and PAC generation stay unchanged. R-2 spec review returned 0 blocking and 2 should-fix findings, both applied here; owner accepted Q1: A on 2026-12-19. All tests in the Test Plan are planned unit and workflow tests using local sockets and fakes. Acceptance authorizes breaking this spec into tasks and implementing it on a feature branch; shipping and merging remain separate approvals.

### Background

**Harm statement.** Any user running VS Code Remote-SSH alongside SSM Connect web forwards can hit a local port collision whenever VS Code auto-forwards a remote dev server port that matches a configured local forward. Today that takes down the SOCKS listener and every other routed site, with no recovery until the user finds and kills the colliding listener. The simplest alternative without code changes is documenting that users should disable VS Code auto-forwarding or manually pick non-overlapping ports; that loses to isolating busy forwards because VS Code auto-forwards dynamically and users cannot always predict collisions in advance.

Current state observed in source:

- `SSHArguments.webForwards` passes `-o ExitOnForwardFailure=yes` (`SSMConnectKit/Sources/SSMConnectWorkflow/SSHArguments.swift:43`) together with `-D 127.0.0.1:<socksPort>` (`SSHArguments.swift:46`) and one `-L 127.0.0.1:<localPort>:<remoteHost>:<remotePort>` per local forward (`SSHArguments.swift:47-49`).
- Both macOS (`SSMConnectKit/Sources/SSMConnectMacOS/SSHTunnel.swift:21-26,60`) and the cross-platform helper (`SSMConnectKit/Sources/SSMConnectHelperCore/ProcessAdapters.swift:48-53`) check ports with TCP `connect()` to `127.0.0.1` (`SystemPortProbe.occupant(of:)` in `SSMConnectKit/Sources/SSMConnectMacOS/PluginProcess.swift:108-158` and `ProcessSSHTunnel.start` in `ProcessAdapters.swift:48-50`) and throw `TunnelError.localPortInUse` before launching `ssh`, failing the entire tunnel if any single port is busy.
- `WebForwardsStateMachine.establish` passes the full `WebForwardsConfiguration` straight into `tunnel.start` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:315-316`) with no per-forward availability state (`WebForwardsStateMachine.swift:8-16`).
- `HelperRuntime.details()` (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:396-428`) returns a flat `[String: String]` map with `"web.state"` (`State.rawValue`, such as `"On"`) and `"web.forwards"` (JSON string). Today `MenuContentView.swift:179-188`, `windows/src/SSMConnect.App/Shell/TrayMenu.cs:55`, `linux/src/tray.cpp:56` and `HelperRuntime.openForward` (`HelperRuntime.swift:479-488`) treat every configured forward as openable whenever web forwards are `On`.

## Scope

In:

- Pre-start local TCP `connect()` probe to `127.0.0.1:<port>` for configured local forwards and the SOCKS port through a testable `LocalPortProbing` protocol in `SSMConnectWorkflow`, wired from `MacOSWorkflow` (reusing `SystemPortProbe`) and `HelperRuntime` (reusing `ProcessSSHTunnel`'s probe logic).
- Best-effort owning-process lookup on macOS, Linux and Windows when a port is busy, degrading cleanly to name and port alone if process inspection is unavailable or denied.
- Filtering busy local forwards out of the `WebForwardsConfiguration` passed to `SSHArguments.webForwards`, while keeping `-o ExitOnForwardFailure=yes` and tunnel-level `TunnelError.localPortInUse` checks as a defence-in-depth guard.
- Exposing per-forward unavailable status on `WebForwardsStateMachine` (`unavailableForwards`) and in `HelperRuntime.details()` under `"web.unavailableForwards"`, gating `HelperRuntime.openForward` against opening unavailable forwards, and rendering unavailable forwards as disabled with their reason in macOS `MenuContentView`, Windows `TrayMenu` and Linux `tray.cpp`.
- Rechecking unavailable forwards on reconnect or explicit restart (no background polling, per Q1: A).

Out:

- Running a separate `ssh` process per local forward. Keeping one SSH session avoids multiplying SSM sessions, ephemeral keys and child processes.
- Killing or taking over the process that holds the colliding port.
- Automatically reassigning a colliding local forward to a different port, which would break bookmarked URLs and links.
- Persisting web forwards across app relaunches or changing transient reconnect retry limits (covered separately by [vhco-pro/ssm-connect#59](https://github.com/vhco-pro/ssm-connect/issues/59)).

## Design

### Port probing and process attribution

Add a `LocalPortProbing` protocol in `SSMConnectWorkflow` with platform implementations injected by `MacOSWorkflow` (`SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift:123-146`, wrapping `SystemPortProbe.occupant(of:)`) and `HelperRuntime` (sharing the `127.0.0.1` TCP `connect()` helper with `ProcessSSHTunnel`):

- `probe(port: Int) -> PortProbeResult` attempts a short-timeout TCP `connect()` to `127.0.0.1:<port>` (which reliably detects both `127.0.0.1` and wildcard `0.0.0.0` / dual-stack listeners on macOS, Linux and Windows) and closes the socket immediately. If connect succeeds, it returns `.inUse(ownerProcess: String?)`; if connect fails with connection refused, it returns `.available`.
- Process lookup is strictly best-effort and unprivileged (reusing `SystemPortProbe.occupant(of:)` on macOS, `ss`/`/proc` on Linux, `GetExtendedTcpTable` on Windows). If lookup fails or returns nothing, `ownerProcess` is `nil` and the message still names the forward and port, such as `Dashboard (Local): port 4466 is already in use`.

### Filtering, SSH startup and error classification

In `WebForwardsStateMachine.establish` (`WebForwardsStateMachine.swift:247-318`):

1. Run the port probe immediately after configuration validation (`WebForwardsStateMachine.swift:256`), before `auth.authenticate`, `ec2.resolveInstance` or `ec2.startInstance`.
2. If `configuration.socksPort` is configured, probe it first. If it is in use, throw `WebForwardsError.portInUse` naming SOCKS and the port (plus owner process if known).
3. Probe each entry in `configuration.localForwards`. Partition them into `availableForwards` and `unavailableForwards` (`UnavailableLocalForward(name, localPort, reason, ownerProcess)`).
4. If `configuration.socksPort == nil` and `availableForwards.isEmpty`, throw `WebForwardsError.portInUse` listing the busy forwards.
5. Otherwise proceed through auth, workstation resolution and key setup, and pass a filtered `WebForwardsConfiguration` containing `socksPort` and `availableForwards` to `tunnel.start`, keeping `-o ExitOnForwardFailure=yes` in `SSHArguments.webForwards`. Record `unavailableForwards` on `WebForwardsStateMachine` and log one line per skipped forward.
6. Treat `WebForwardsError.portInUse` as terminal in `WebForwardsStateMachine.run` (`WebForwardsStateMachine.swift:229-234`) so a busy SOCKS port or all-busy local-only profile fails immediately in `.error` without retrying `maxReconnectAttempts` times.
7. On `stop()` or when all forwards become available on a subsequent connect, clear `unavailableForwards`.

### Helper snapshot, openForward gating and menu UI

- `HelperRuntime.details()` (`HelperRuntime.swift:396-428`) keeps `"web.state"` as `State.rawValue` (`"On"`) and adds `"web.unavailableForwards"` containing a JSON-encoded array of `{"name": String, "localPort": Int, "reason": String, "ownerProcess": String?}` (omitted or `"[]"` when empty).
- `HelperRuntime.openForward` (`HelperRuntime.swift:479-488`) checks `web.unavailableForwards` before opening a URL and returns a `HelperError(code: "portInUse", message: <reason>)` if the requested forward is unavailable.
- macOS `MenuContentView` (`MenuContentView.swift:179-188`), Windows `TrayMenu` (`TrayMenu.cs:55`) and Linux `tray.cpp` (`tray.cpp:56`) render unavailable forwards as disabled status entries even when `openPath` is empty, keeping the `"Open \(forward.name)"` button title unchanged in `MenuContentView` (for `scripts/check-macos-parity.mjs` and `contracts/macos-parity.json`) and showing the port-in-use reason as non-interactive text.

### Partial failure, races and rollback

- **TOCTOU race between probe and `ssh` bind.** Another process can claim a free port after the initial probe and before `ssh` binds. `tunnel.start` then throws either `TunnelError.localPortInUse` (from the tunnel's pre-spawn check before `ssh` launches) or `WebForwardsError.sshNotReady` (if `ssh` launched and exited immediately on `ExitOnForwardFailure=yes`). On either error during initial tunnel startup, `establish` re-probes once:
  - If re-probing finds `socksPort` busy, or leaves `socksPort == nil` with zero available forwards, throw `WebForwardsError.portInUse`.
  - If re-probing finds one or more newly busy local forwards and at least SOCKS or one local forward remains, merge them into `unavailableForwards` and retry `tunnel.start` once with the narrowed configuration, requesting a fresh `ssm.startSSHSession` if `ssh` had already launched and consumed the single-use session token.
  - If re-probing finds no newly busy ports, rethrow the original error.
- **Concurrent configuration updates.** `WebForwardsStateMachine.apply` (`WebForwardsStateMachine.swift:69-91`) already defers transport changes into `pendingProfile` while `task != nil`; `unavailableForwards` is owned on `@MainActor` and cleared whenever `applyPendingConfiguration` restarts the tunnel.
- **Upgrade and rollback.** No persisted file format or profile schema changes. Rolling back restores the previous all-or-nothing bind behavior without migration.

## Acceptance Criteria

- [x] AC-01: When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward in `unavailableForwards` with its name and port (and process name when available).
      Evidence: `swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments"`, `59466fa`, 2/2 passed (real `127.0.0.1` listener + `SSHArguments`), fake SSH process.
- [x] AC-02: When the SOCKS port itself is already bound, starting web forwards fails immediately after configuration validation (before authentication, EC2 startup or opening an SSM session), does not retry on auto-reconnect, and reports a clear error naming the SOCKS port.
      Evidence: `swift test --package-path SSMConnectKit --filter "busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect"`, `59466fa`, 2/2 passed (zero AWS calls, zero auto-reconnect retries), fake probe.
- [x] AC-03: When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails before any AWS call and names the busy port(s).
      Evidence: `swift test --package-path SSMConnectKit --filter allLocalForwardsBusyFailsBeforeAWS`, `59466fa`, passed (zero AWS calls), fake probe.
- [x] AC-04: When a local forward port becomes busy between the initial probe and OpenSSH startup (throwing either `TunnelError.localPortInUse` or `WebForwardsError.sshNotReady`), a single re-probe isolates the newly busy forward, requests a fresh SSM session if needed, and brings SOCKS and remaining forwards up; if no valid ports remain, it fails with `WebForwardsError.portInUse`.
      Evidence: `swift test --package-path SSMConnectKit --filter "toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck"`, `59466fa`, 2/2 passed (`sshNotReady` fresh session, `localPortInUse` reused session, busy SOCKS failure), fake probe.
- [ ] AC-05: `HelperRuntime.details()` exposes `"web.unavailableForwards"` JSON alongside `"web.state": "On"`, `HelperRuntime.openForward` refuses to open an unavailable forward, and macOS, Windows and Linux tray menus render unavailable forwards as disabled with their reason.
      Evidence: R-8 (`4a35845`) returned `not verified` because `unavailableForwardInDetailsAndRefusedByOpenForward`, `MenuContentViewTests.unavailableLocalForwardsDisabledWithReason`, and `node scripts/check-macos-parity.mjs` passed on macOS, while Windows `TheTrayShowsUnavailableLocalForwardsAsDisabledWithReason` and Linux `trayShowsUnavailableLocalForwardsAsDisabledWithReason` only run on Windows/Linux shell builds (CI runs those on tagged release jobs).
- [x] AC-06: On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from `unavailableForwards`.
      Evidence: `swift test --package-path SSMConnectKit --filter freedForwardRestoredOnReconnect`, `59466fa`, passed, fake probe.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | Workflow test in `WebForwardsStateMachineTests` with a fake `LocalPortProbing` and a real loopback TCP listener test verifying `.on` state, `SSHArguments` omitting only the busy `-L` port while keeping `-D`, and `unavailableForwards` naming the forward and port. |
| AC-02 | Workflow test where the SOCKS port probe returns `.inUse`, verifying immediate `.error`, zero calls to `auth.authenticate`, `ec2.startInstance` and `ssm.startSSHSession`, and no reconnect retries. |
| AC-03 | Workflow test with `socksPort == nil` and all local forwards `.inUse`, verifying immediate `.error` before any AWS or tunnel call. |
| AC-04 | Workflow tests covering both `TunnelError.localPortInUse` and `WebForwardsError.sshNotReady` on first `tunnel.start` where re-probing finds one newly busy forward (verifying fresh `ssm.startSSHSession` on `sshNotReady` and `.on` with remaining forwards) and where re-probing finds `socksPort` busy (verifying `.error` with `WebForwardsError.portInUse`). |
| AC-05 | Helper tests in `SSMConnectHelperTests` verifying `HelperRuntime.details()` emits `"web.state": "On"` and `"web.unavailableForwards"` JSON and `openForward` returns `portInUse` for the busy forward, plus shell/UI unit tests for macOS `MenuContentView`, Windows `TrayMenu` and Linux `tray.cpp`. |
| AC-06 | Workflow test where a reconnect occurs after the probe switches from `.inUse` to `.available`, verifying the forward is passed to `tunnel.start` and `unavailableForwards` is empty. |

## Tasks

- [x] T1 `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift` - add failing workflow tests for busy local forward isolation, busy SOCKS pre-auth failure, all-busy local-only failure, single TOCTOU re-probe/retry, and reconnect recovery; fails before port probing exists (AC-01, AC-02, AC-03, AC-04, AC-06)
  - Evidence: `swift test --package-path SSMConnectKit --filter busyLocalForwardIsolated` failed to build (`cannot find type 'LocalPortProbing' in scope`) before T2 implementation.
- [x] T2 `SSMConnectKit/Sources/SSMConnectWorkflow/`, `SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift`, `SSMConnectKit/Sources/SSMConnectHelperCore/HelperComposition.swift`, `SSMConnectKit/Sources/SSMConnectHelperCore/ProcessTunnel.swift` - add `LocalPortProbing`, `UnavailableLocalForward`, `WebForwardsError.portInUse`, pre-auth port probing/filtering, single TOCTOU re-probe/retry, and platform wiring; T1 and full `SSMConnectKit` tests pass (AC-01, AC-02, AC-03, AC-04, AC-06)
  - Evidence: all 5 new port isolation tests passed (`swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|busySocksPortFailsBeforeAWS|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|freedForwardRestoredOnReconnect"`, 5/5 passed).
- [x] T3 `SSMConnectKit/Tests/SSMConnectHelperTests/` - add failing helper tests verifying `HelperRuntime.details()` emits `"web.unavailableForwards"` alongside `"web.state": "On"` and `openForward` returns `portInUse` for an unavailable forward; fails before helper snapshot and gating exist (AC-05)
  - Evidence: `swift test --package-path SSMConnectKit --filter unavailableForwardInDetailsAndRefusedByOpenForward` failed (`details["web.unavailableForwards"] -> nil`).
- [x] T4 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift`, `SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift`, `windows/src/SSMConnect.App/Shell/TrayMenu.cs`, `linux/src/tray.cpp`, `windows/tests/SSMConnect.App.Tests/`, `linux/tests/` - expose `"web.unavailableForwards"`, gate `openForward`, render disabled unavailable forwards in all three tray menus while keeping `"Open \(forward.name)"` parity, and verify T3, `SSMConnectKit` tests and `node scripts/check-macos-parity.mjs` pass (AC-05)
  - Evidence: full `swift test --package-path SSMConnectKit` passed (exit 0) and `node scripts/check-macos-parity.mjs` passed (`103 controls, all in the inventory`).

## Open Questions

None. (Q1 settled 2026-12-19: Option A - recheck unavailable local forwards only on reconnect or manual retry, without background polling or mid-session SSH restarts.)

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-18 | R-1 | spec | `7329e5c` | unknown | procedural | 3 blocking, 4 should-fix; model identity not attested |
| 2026-12-18 | R-2 | spec | `72f7aa4` | unknown | procedural | 0 blocking, 2 should-fix; model identity not attested |
| 2026-12-19 | R-3 | spec | `23595ff` | unknown | procedural | 1 blocking (malformed acceptance row), 1 nit; model identity not attested |
| 2026-12-19 | R-4 | spec | `e80aecf` | unknown | procedural | NO FINDINGS; model identity not attested |
| 2026-12-19 | R-4 | spec | `e80aecf` | n/a | n/a | accepted by owner |
| 2026-12-19 | R-5 | implementation | `9f87075` | unknown | procedural | AC-03 and AC-06 met; AC-01, AC-02, AC-04, AC-05 untested; TrayMenu.cs cast bug; model identity not attested |
| 2026-12-19 | R-6 | implementation | `59466fa` | unknown | procedural | AC-01, AC-02, AC-03, AC-04, AC-06 met; AC-05 untested on macOS (Windows/Linux CI pending); model identity not attested |
| 2026-12-19 | R-7 | implementation | `cc52d44` | unknown | procedural | AC-01, AC-02, AC-03, AC-04, AC-06 met; AC-05 untested (helper, parity & Windows tray passed; no unit test for macOS/Linux tray rendering); model identity not attested |
| 2026-12-19 | R-8 | implementation | `4a35845` | unknown | procedural | AC-01, AC-02, AC-03, AC-04, AC-06 met; AC-05 not verified (helper, macOS UI & parity passed; Windows/Linux shell tests exist but only run on release CI); model identity not attested |

### R-1

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design, Acceptance Criteria (AC-05), Test Plan (AC-05)
EVIDENCE: HelperRuntime.details() (SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:396-428) returns a flat [String: String] map with "web.*" keys, where "web.state" uses WebForwardsStateMachine.State.rawValue ("On", not "on", per SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:8) and "web.forwards" is a JSON-encoded string. By contrast, startWebForwards (HelperRuntime.swift:733-745) returns a command result ["state": "on"], not a state snapshot. Test Plan for AC-05 requires verifying a serialized payload with unavailableForwards and state: "on", while Design omits the HelperRuntime key name and JSON schema entirely.
PROPOSAL: Define the exact HelperRuntime.details() key and JSON schema for unavailable forwards alongside "web.state": "On" in Design, and update AC-05 and its Test Plan row to match that snapshot format.

FINDING: F-02
KIND: factual
SEVERITY: blocking
WHERE: Context (Background), Scope, Design (Port probing and process attribution)
EVIDENCE: Design (line 70) specifies that probe(port:) "attempts a non-exclusive bind check on 127.0.0.1:<port>". A non-exclusive bind (SO_REUSEADDR) succeeds on Windows even when another process is already bound to 127.0.0.1:<port>, and on macOS and Linux can succeed when another process listens on 0.0.0.0:<port>, reporting .available while the port is busy. In addition, the repository already probes ports with TCP connect() to 127.0.0.1 in SystemPortProbe.occupant(of:) (SSMConnectKit/Sources/SSMConnectMacOS/PluginProcess.swift:108-158) and ProcessSSHTunnel.start (SSMConnectKit/Sources/SSMConnectHelperCore/ProcessAdapters.swift:48-50), and both SSHTunnel.start (SSMConnectKit/Sources/SSMConnectMacOS/SSHTunnel.swift:21-26) and ProcessSSHTunnel.start throw TunnelError.localPortInUse before launching ssh, which Background omits.
PROPOSAL: Specify a probe mechanism that reliably detects both loopback and wildcard (0.0.0.0 or dual-stack) listeners on macOS, Linux, and Windows (such as TCP connect() to 127.0.0.1:<port>, matching SystemPortProbe and ProcessSSHTunnel), and state how LocalPortProbing replaces or integrates with the existing pre-spawn port checks in SSHTunnel and ProcessSSHTunnel.

FINDING: F-03
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter (covers), Context (Owner summary), Scope, Design, Acceptance Criteria, Test Plan
EVIDENCE: Owner summary (line 31) promises that "Unavailable forwards appear as unavailable in the state snapshot and tray/menu UI instead of taking the whole web-forwards state to Error." However, Design, Acceptance Criteria (AC-01 to AC-06), Test Plan, and covers include no UI changes for macOS (SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift:179-188), Windows (windows/src/SSMConnect.App/Shell/TrayMenu.cs:55), or Linux (linux/src/tray.cpp:56). Today MenuContentView.swift:179-186 and HelperRuntime.openForward (HelperRuntime.swift:479-488) allow opening any configured forward whenever web.state == .on, which would route the user to the colliding process on a busy port.
PROPOSAL: Either add tray/menu UI rendering and openForward gating for unavailable forwards to Scope, Design, Acceptance Criteria, Test Plan, and covers, or move UI changes to Scope (Out) and update the Owner summary so it matches the normative baseline.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Context (Owner summary), Open Questions (Q1)
EVIDENCE: Owner summary (line 33) states "Unavailable forwards are rechecked on the next reconnect or explicit retry, or on a periodic check if you choose Option A in Q1." In Open Questions (Q1) (lines 117-122), Option A is "Recheck on reconnect or manual retry" and Option B is "Periodic background poll that restarts SSH when a port frees".
PROPOSAL: Change "Option A in Q1" to "Option B in Q1" in the Owner summary so the summary matches Q1.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Design (Filtering and SSH startup, Partial failure, races and rollback), Acceptance Criteria (AC-04), Test Plan (AC-04)
EVIDENCE: In WebForwardsStateMachine.establish (WebForwardsStateMachine.swift:309-316), ssm.startSSHSession is called once before tunnel.start. Once SSHTunnel.start (SSHTunnel.swift:34-44) or ProcessSSHTunnel.start (ProcessAdapters.swift:58-67) launches ssh, the single-use SSM session token is passed to session-manager-plugin and an immediate exit throws WebForwardsError.sshNotReady (whereas a tunnel pre-spawn check throws TunnelError.localPortInUse). Design (line 85) says to re-probe once and retry startup with the remaining forwards, without stating whether the retry opens a fresh SSM session, whether TunnelError.localPortInUse triggers the re-probe, or how the retry behaves if re-probing finds the SOCKS port busy or leaves socksPort == nil with zero remaining forwards (which would fail ProfileEditorValidation.webForwardsError at SSHArguments.swift:28 instead of reporting WebForwardsError.portInUse).
PROPOSAL: Specify in Design that the single TOCTOU retry requests a fresh ssm.startSSHSession when ssh has already launched, handles both WebForwardsError.sshNotReady and TunnelError.localPortInUse (if tunnel-level port checks remain), and fails with WebForwardsError.portInUse if re-probing finds the SOCKS port busy or leaves no ports to forward.

FINDING: F-06
KIND: factual
SEVERITY: should-fix
WHERE: Design (Filtering and SSH startup), Acceptance Criteria (AC-02, AC-03), Test Plan (AC-02, AC-03)
EVIDENCE: Design (line 77) says to throw WebForwardsError.portInUse "before generating SSH keys or opening an SSM session", and AC-02 says "before opening an SSM session". In WebForwardsStateMachine.establish (WebForwardsStateMachine.swift:247-318), authentication, EC2 resolution, starting a stopped EC2 instance (lines 272-282), SSM readiness polling, and PAC writing all run before key generation (line 299), so two implementers could place the probe either right after configuration validation (line 256) or just before line 299 (starting an EC2 instance before failing on a busy local port). In addition, WebForwardsStateMachine.run (lines 229-234) does not treat WebForwardsError as terminal, leaving undefined whether WebForwardsError.portInUse during auto-reconnect fails immediately or retries maxReconnectAttempts times.
PROPOSAL: Specify in Design that the pre-start port probe runs immediately after configuration validation in establish (before authentication and EC2 startup), and state whether WebForwardsError.portInUse is terminal during auto-reconnect.

FINDING: F-07
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter (covers)
EVIDENCE: Frontmatter covers (lines 6-14) lists only SSHArguments.swift and WebForwardsStateMachine.swift under SSMConnectKit/Sources/SSMConnectWorkflow/, omitting SSHAccess.swift (where WebForwardsError is defined at SSMConnectKit/Sources/SSMConnectWorkflow/SSHAccess.swift:4) and any new file defining LocalPortProbing. It also omits SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift (lines 123-146), where WebForwardsStateMachine wires macOS dependencies. Under conventions/feature-documents.md (line 44), covers must list every path whose change can affect the feature.
PROPOSAL: Update covers to include SSMConnectKit/Sources/SSMConnectWorkflow/ (or SSHAccess.swift and the new port-probing file explicitly) and SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift, along with any UI or platform adapter paths added for F-02 and F-03.

### R-2

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design (Helper snapshot, openForward gating and menu UI), Acceptance Criteria (AC-05)
EVIDENCE: In SSMConnectKit/Sources/SSMConnectDomain/ConnectionProfile.swift:118, LocalForward.openPath is optional and defaults to nil (for example, the "Raw" forward in windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs:340). Today MenuContentView.swift:179-188, TrayMenu.cs:59-68 (via ParityControls.g.cs:25), and tray.cpp:61-68 (via parity_controls.inc:19) skip forwards whose openPath is empty. In addition, scripts/check-macos-parity.mjs checks MenuContentView.swift against contracts/macos-parity.json:344-360, which requires the exact Button title "Open \(forward.name)". Design (line 98) and AC-05 (line 115), added for R-1 F-03, do not state whether unavailable forwards without openPath are shown in the tray menus or whether MenuContentView keeps the "Open \(forward.name)" button title unchanged (displaying the reason in a separate Text row) to stay compliant with scripts/check-macos-parity.mjs.
PROPOSAL: Specify in Design that tray menus render unavailable forwards as disabled status entries even when openPath is empty, and that MenuContentView keeps the "Open \(forward.name)" button title unchanged while rendering the port-in-use reason as non-interactive text (or updates contracts/macos-parity.json and generated shell control tables if the control title changes).

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter (covers)
EVIDENCE: Production wiring of HelperServices for Windows and Linux lives in SSMConnectKit/Sources/SSMConnectHelperCore/HelperComposition.swift:110-143 (not HelperRuntime.swift), and the shared tcpConnects helper lives in SSMConnectKit/Sources/SSMConnectHelperCore/ProcessTunnel.swift:100. In addition, Test Plan AC-05 (line 126), added for R-1 F-03, requires shell/UI unit tests for macOS MenuContentView, Windows TrayMenu (windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs:330-352), and Linux tray.cpp (linux/tests/shell_test.cpp), none of which are matched by covers (lines 9-22), which only lists WebForwardsStateMachineTests.swift under SSMConnectKitTests/ and omits HelperComposition.swift, ProcessTunnel.swift, windows/tests/SSMConnect.App.Tests/, and linux/tests/. This traces to the R-1 F-03 and F-07 revisions.
PROPOSAL: Add SSMConnectKit/Sources/SSMConnectHelperCore/HelperComposition.swift, SSMConnectKit/Sources/SSMConnectHelperCore/ProcessTunnel.swift (or SSMConnectKit/Sources/SSMConnectHelperCore/), windows/tests/SSMConnect.App.Tests/, linux/tests/, and the macOS UI test path under SSMConnectKit/Tests/SSMConnectKitTests/ to covers.

### R-3

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Review Log (line 141)
EVIDENCE: Running `vh-adlc lint docs/specs/web-forwards-port-isolation.md --repo /Users/michielvh/code/ssm-connect --plugin-pin bde4301e1da4e73f3fb564a1323dcaa6310819f0` fails with `id-duplicate: review R-2 has more than one Review Log row` at line 141, and `vh-adlc gate planned` fails with `accepted: there is no acceptance row` and `spec_review_fresh: the latest spec review is stale: baseline-changed`. Line 141 (`| 2026-12-19 | R-2 | spec | `f9c7b16` | n/a | n/a | accepted by owner (Q1: A) |`) violates `conventions/feature-documents.md` (lines 189, 298), which requires an acceptance row's `Outcome` to be exactly `accepted by owner`; appending `(Q1: A)` causes `vh-adlc` to parse it as a duplicate `R-2` review row instead of an acceptance row. It also cites commit `f9c7b16` while R-2 reviewed `72f7aa4` and commit `23595ff` modified the normative baseline (`covers`, `Scope`, `Design`), so R-2 is stale and cannot carry acceptance for the current baseline (`conventions/feature-documents.md`, line 347). This traces to commit `23595ff`.
PROPOSAL: Remove the malformed `R-2` acceptance row at line 141, run a fresh spec review on the fixed commit, and append an acceptance row with `Outcome` set to exactly `accepted by owner` naming that clean review and commit once the owner accepts.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Frontmatter (status_description, line 3)
EVIDENCE: Frontmatter line 3 says `status_description: "Reviewed draft for #60 (R-2 clean, 0 blocking; 2 should-fix applied); ready for owner acceptance and Q1."`, contradicting Owner summary (lines 39, 41) and Open Questions (line 133), which state Q1 was decided (Option A) on 2026-12-19, and contradicting `vh-adlc next` (`spec review`, because the normative baseline changed after R-2). This traces to commit `23595ff`.
PROPOSAL: Update `status_description` so it reflects that Q1 is settled and the draft awaits a fresh spec review and owner acceptance.

### R-4

NO FINDINGS

### R-5

CRITERION: AC-01 When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward in `unavailableForwards` with its name and port (and process name when available).
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter busyLocalForwardIsolated`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, `busyLocalForwardIsolated` passed with `FakeLocalPortProbe`, no test binds a real loopback TCP listener on `127.0.0.1` or exercises `MacOSLocalPortProbe`, `HelperLocalPortProbe`, or `SSHArguments.webForwards` on the filtered configuration as required by AC-01 and its Test Plan.

CRITERION: AC-02 When the SOCKS port itself is already bound, starting web forwards fails immediately after configuration validation (before authentication, EC2 startup or opening an SSM session), does not retry on auto-reconnect, and reports a clear error naming the SOCKS port.
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter busySocksPortFailsBeforeAWS`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, `busySocksPortFailsBeforeAWS` passed for initial `connect()` checking `.error`, port `1080`, and zero EC2/SSM/tunnel calls, it does not assert zero `auth.authenticate` calls and never exercises auto-reconnect (`reconnecting == true`) or counts retries (`sleep` is `{ _ in }`), so removing `isPortInUse` from `terminal` in `WebForwardsStateMachine.run` would not fail the test.

CRITERION: AC-03 When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails before any AWS call and names the busy port(s).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter allLocalForwardsBusyFailsBeforeAWS`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, passed verifying `.error` naming port `4466` with `ec2.resolveCount == 0` and `ssm.startSSHSessionCount == 0` when `socksPort` is `nil`, uses `FakeLocalPortProbe` while source inspection of `WebForwardsStateMachine.establish` confirms `selectAvailableForwards` runs before `auth.authenticate`.

CRITERION: AC-04 When a local forward port becomes busy between the initial probe and OpenSSH startup (throwing either `TunnelError.localPortInUse` or `WebForwardsError.sshNotReady`), a single re-probe isolates the newly busy forward, requests a fresh SSM session if needed, and brings SOCKS and remaining forwards up; if no valid ports remain, it fails with `WebForwardsError.portInUse`.
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter toctouRaceIsolatesAndRetries`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, passed only for `WebForwardsError.sshNotReady` with a remaining free forward, no test covers the `TunnelError.localPortInUse` path or the failure path where re-probing finds `socksPort` busy or leaves no valid ports and throws `WebForwardsError.portInUse`.

CRITERION: AC-05 `HelperRuntime.details()` exposes `"web.unavailableForwards"` JSON alongside `"web.state": "On"`, `HelperRuntime.openForward` refuses to open an unavailable forward, and macOS, Windows and Linux tray menus render unavailable forwards as disabled with their reason.
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter unavailableForwardInDetailsAndRefusedByOpenForward` and `node scripts/check-macos-parity.mjs`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, helper test passed and parity check passed (`103 controls, all in the inventory`), no unit test covers rendering unavailable forwards as disabled with their reason in macOS `MenuContentView`, Windows `TrayMenu`, or Linux `tray.cpp`, and `windows/src/SSMConnect.App/Shell/TrayMenu.cs` casts `(string?)forward["localPort"]` which throws on integer `localPort` in `windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs:340`.

CRITERION: AC-06 On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from `unavailableForwards`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter freedForwardRestoredOnReconnect`, `9f8707572b0bc68e5fe94f112885035b7dd3ffa8`, passed verifying that after `probe.setFree(4466)` and `simulateDrop()`, reconnect passes port `4466` to `tunnel.start` and clears `unavailableForwards`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

### R-6

CRITERION: AC-01 When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward in `unavailableForwards` with its name and port (and process name when available).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `busyLocalForwardIsolated` and `realLoopbackPortIsolatedFromSSHArguments` passed verifying `.on` state, `MacOSLocalPortProbe` against a real `127.0.0.1` TCP listener, `SSHArguments.webForwards` omitting only the busy `-L` port while keeping `-D`, and `unavailableForwards` recording name, port, and owner process, uses `FakeSSHTunnel` for the SSH process itself.

CRITERION: AC-02 When the SOCKS port itself is already bound, starting web forwards fails immediately after configuration validation (before authentication, EC2 startup or opening an SSM session), does not retry on auto-reconnect, and reports a clear error naming the SOCKS port.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `busySocksPortFailsBeforeAWS` and `busySocksPortTerminalOnAutoReconnect` passed verifying immediate `.error` naming port `1080`, zero EC2/SSM/tunnel calls on initial connect, and zero auth/refresh calls plus zero post-failure retries during auto-reconnect, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-03 When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails before any AWS call and names the busy port(s).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `allLocalForwardsBusyFailsBeforeAWS` passed verifying `.error` naming port `4466` with `ec2.resolveCount == 0` and `ssm.startSSHSessionCount == 0` when `socksPort` is `nil` while `WebForwardsStateMachine.establish` runs `selectAvailableForwards` before `auth.authenticate`, uses `FakeLocalPortProbe`.

CRITERION: AC-04 When a local forward port becomes busy between the initial probe and OpenSSH startup (throwing either `TunnelError.localPortInUse` or `WebForwardsError.sshNotReady`), a single re-probe isolates the newly busy forward, requests a fresh SSM session if needed, and brings SOCKS and remaining forwards up; if no valid ports remain, it fails with `WebForwardsError.portInUse`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `toctouRaceIsolatesAndRetries` and `toctouLocalPortInUseAndBusySocksRecheck` passed covering `WebForwardsError.sshNotReady` with a fresh SSM session (`startSSHSessionCount == 2`), `TunnelError.localPortInUse` reusing the SSM session (`startSSHSessionCount == 1`), and re-probing a busy SOCKS port failing with `.error` naming `1080`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-05 `HelperRuntime.details()` exposes `"web.unavailableForwards"` JSON alongside `"web.state": "On"`, `HelperRuntime.openForward` refuses to open an unavailable forward, and macOS, Windows and Linux tray menus render unavailable forwards as disabled with their reason.
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` and `node scripts/check-macos-parity.mjs`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `unavailableForwardInDetailsAndRefusedByOpenForward` passed and parity check passed (`103 controls, all in the inventory`), no unit test covers rendering unavailable forwards as disabled with their reason in macOS `MenuContentView` or Linux `linux/src/tray.cpp` as required by the AC-05 Test Plan, and the new Windows test `TheTrayShowsUnavailableLocalForwardsAsDisabledWithReason` in `windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs` cannot run on macOS.

CRITERION: AC-06 On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from `unavailableForwards`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit`, `59466faded279c9705d34c3eb283c5fcbd09f92a`, `freedForwardRestoredOnReconnect` passed verifying that after `probe.setFree(4466)` and `simulateDrop()`, reconnect passes port `4466` to `tunnel.start` and clears `unavailableForwards`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

### R-7

CRITERION: AC-01 When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward in `unavailableForwards` with its name and port (and process name when available).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments"`, `cc52d44280599f2343fc70616c2159729206b913`, 2/2 passed verifying `.on` state, `MacOSLocalPortProbe` against a real `127.0.0.1` TCP listener, `SSHArguments.webForwards` omitting only the busy `-L` port while keeping `-D`, and `unavailableForwards` recording name, port, and owner process, uses `FakeSSHTunnel` for the SSH process.

CRITERION: AC-02 When the SOCKS port itself is already bound, starting web forwards fails immediately after configuration validation (before authentication, EC2 startup or opening an SSM session), does not retry on auto-reconnect, and reports a clear error naming the SOCKS port.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect"`, `cc52d44280599f2343fc70616c2159729206b913`, 2/2 passed verifying immediate `.error` naming port `1080`, zero EC2/SSM/tunnel calls on initial connect, and zero auth/refresh calls plus zero post-failure retries during auto-reconnect, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-03 When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails before any AWS call and names the busy port(s).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter allLocalForwardsBusyFailsBeforeAWS`, `cc52d44280599f2343fc70616c2159729206b913`, passed verifying `.error` naming port `4466` with `ec2.resolveCount == 0` and `ssm.startSSHSessionCount == 0` when `socksPort` is `nil` while `WebForwardsStateMachine.establish` calls `selectAvailableForwards` before `auth.authenticate`, uses `FakeLocalPortProbe`.

CRITERION: AC-04 When a local forward port becomes busy between the initial probe and OpenSSH startup (throwing either `TunnelError.localPortInUse` or `WebForwardsError.sshNotReady`), a single re-probe isolates the newly busy forward, requests a fresh SSM session if needed, and brings SOCKS and remaining forwards up; if no valid ports remain, it fails with `WebForwardsError.portInUse`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck"`, `cc52d44280599f2343fc70616c2159729206b913`, 2/2 passed covering `WebForwardsError.sshNotReady` with a fresh SSM session (`startSSHSessionCount == 2`), `TunnelError.localPortInUse` reusing the SSM session (`startSSHSessionCount == 1`), and re-probing a busy SOCKS port failing with `.error` naming `1080`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-05 `HelperRuntime.details()` exposes `"web.unavailableForwards"` JSON alongside `"web.state": "On"`, `HelperRuntime.openForward` refuses to open an unavailable forward, and macOS, Windows and Linux tray menus render unavailable forwards as disabled with their reason.
VERDICT: untested
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter unavailableForwardInDetailsAndRefusedByOpenForward`, `node scripts/check-macos-parity.mjs`, and `gh pr checks 67 -R vhco-pro/ssm-connect`, `cc52d44280599f2343fc70616c2159729206b913` (source tree identical to `59466faded279c9705d34c3eb283c5fcbd09f92a`), helper test passed, parity check passed (`103 controls, all in the inventory`), and CI `helper (windows-2025)` passed covering Windows `TheTrayShowsUnavailableLocalForwardsAsDisabledWithReason`, no unit test covers rendering unavailable forwards as disabled with their reason in macOS `SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift` or Linux `linux/src/tray.cpp` (`linux/tests/shell_test.cpp` has no test for `web.unavailableForwards`).

CRITERION: AC-06 On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from `unavailableForwards`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter freedForwardRestoredOnReconnect`, `cc52d44280599f2343fc70616c2159729206b913`, passed verifying that after `probe.setFree(4466)` and `simulateDrop()`, reconnect passes port `4466` to `tunnel.start` and clears `unavailableForwards`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

### R-8

CRITERION: AC-01 When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward in `unavailableForwards` with its name and port (and process name when available).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `busyLocalForwardIsolated` and `realLoopbackPortIsolatedFromSSHArguments` passed verifying `.on` state, `MacOSLocalPortProbe` against a real `127.0.0.1` TCP listener, `SSHArguments.webForwards` omitting only the busy `-L` port while keeping `-D`, and `unavailableForwards` recording name, port, and owner process, uses `FakeSSHTunnel` for the SSH process.

CRITERION: AC-02 When the SOCKS port itself is already bound, starting web forwards fails immediately after configuration validation (before authentication, EC2 startup or opening an SSM session), does not retry on auto-reconnect, and reports a clear error naming the SOCKS port.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `busySocksPortFailsBeforeAWS` and `busySocksPortTerminalOnAutoReconnect` passed verifying immediate `.error` naming port `1080`, zero EC2/SSM/tunnel calls on initial connect, and zero auth/refresh calls plus zero post-failure retries during auto-reconnect, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-03 When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails before any AWS call and names the busy port(s).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `allLocalForwardsBusyFailsBeforeAWS` passed verifying `.error` naming port `4466` with `ec2.resolveCount == 0` and `ssm.startSSHSessionCount == 0` when `socksPort` is `nil`, uses `FakeLocalPortProbe`.

CRITERION: AC-04 When a local forward port becomes busy between the initial probe and OpenSSH startup (throwing either `TunnelError.localPortInUse` or `WebForwardsError.sshNotReady`), a single re-probe isolates the newly busy forward, requests a fresh SSM session if needed, and brings SOCKS and remaining forwards up; if no valid ports remain, it fails with `WebForwardsError.portInUse`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `toctouRaceIsolatesAndRetries` and `toctouLocalPortInUseAndBusySocksRecheck` passed covering `WebForwardsError.sshNotReady` with a fresh SSM session (`startSSHSessionCount == 2`), `TunnelError.localPortInUse` reusing the SSM session (`startSSHSessionCount == 1`), and re-probing a busy SOCKS port failing with `.error` naming `1080`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

CRITERION: AC-05 `HelperRuntime.details()` exposes `"web.unavailableForwards"` JSON alongside `"web.state": "On"`, `HelperRuntime.openForward` refuses to open an unavailable forward, and macOS, Windows and Linux tray menus render unavailable forwards as disabled with their reason.
VERDICT: not verified
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `node scripts/check-macos-parity.mjs`, and `gh run view 50452327820 -R vhco-pro/ssm-connect`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `unavailableForwardInDetailsAndRefusedByOpenForward`, `MenuContentViewTests.unavailableLocalForwardsDisabledWithReason`, and `check-macos-parity.mjs` (`103 controls, all in the inventory`) passed locally, while `TheTrayShowsUnavailableLocalForwardsAsDisabledWithReason` in `windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs` and `trayShowsUnavailableLocalForwardsAsDisabledWithReason` in `linux/tests/shell_test.cpp` were not observed executing because neither can run natively on macOS and CI jobs `helper (windows-2025)` (job `155676233095`) and `helper (ubuntu-24.04)` (job `155676206867`) only run Swift helper tests (`.github/workflows/ci.yml:104-107`, `scripts/linux/test-in-containers.sh:54-58`) rather than `dotnet test windows/SSMConnect.slnx` or the Linux Qt shell tests (which only run on tagged release jobs in `.github/workflows/ci.yml:313,344,440,464`).

CRITERION: AC-06 On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from `unavailableForwards`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit --filter "busyLocalForwardIsolated|realLoopbackPortIsolatedFromSSHArguments|busySocksPortFailsBeforeAWS|busySocksPortTerminalOnAutoReconnect|allLocalForwardsBusyFailsBeforeAWS|toctouRaceIsolatesAndRetries|toctouLocalPortInUseAndBusySocksRecheck|unavailableForwardInDetailsAndRefusedByOpenForward|freedForwardRestoredOnReconnect|MenuContentViewTests"`, `4a35845e241c9a05f87bb223fc0230bd3ce6e7bf`, `freedForwardRestoredOnReconnect` passed verifying that after `probe.setFree(4466)` and `simulateDrop()`, reconnect passes port `4466` to `tunnel.start` and clears `unavailableForwards`, uses `FakeLocalPortProbe` and `FakeSSHTunnel`.

## Sources

- [vhco-pro/ssm-connect#60](https://github.com/vhco-pro/ssm-connect/issues/60): Problem statement, VS Code Remote-SSH port collision context and proposed behavior.
