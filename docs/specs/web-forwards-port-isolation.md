---
status: draft
status_description: "Initial draft for #60; pending spec review and owner decisions."
issue: https://github.com/vhco-pro/ssm-connect/issues/60
goal: "A busy local forward port degrades only that named forward and reports the port conflict, while SOCKS and every other available web forward still start and serve traffic."
covers:
  - SSMConnectKit/Sources/SSMConnectDomain/
  - SSMConnectKit/Sources/SSMConnectWorkflow/SSHArguments.swift
  - SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift
  - SSMConnectKit/Sources/SSMConnectMacOS/SSHTunnel.swift
  - SSMConnectKit/Sources/SSMConnectHelperCore/ProcessAdapters.swift
  - SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift
  - SSMConnectKit/Tests/SSMConnectWorkflowTests/
  - SSMConnectKit/Tests/SSMConnectHelperTests/
---

# Plan: Isolate busy local forward ports from SOCKS and other web forwards

Keep SOCKS and healthy local forwards running when one local forward port is already in use, and report the unavailable forward by name and port.

## Context

### Owner summary

When any local forward port in a profile is already bound by another process, such as VS Code Remote-SSH auto-forwarding a dev server port, the entire web forwards tunnel fails and SOCKS never comes up. That breaks every routed browser site even though only one local forward port collided.

This feature isolates port collisions:

- Before starting the tunnel, the workflow probes each configured local forward port on `127.0.0.1` and records any port already in use as unavailable, naming the forward and port (and owning process name when the platform can read it without elevation).
- The SSH command omits busy local forwards so SOCKS (`-D`) and all free local forwards (`-L`) still bind and serve traffic.
- Unavailable forwards appear as unavailable in the state snapshot and tray/menu UI instead of taking the whole web-forwards state to `Error`.
- A SOCKS port collision still fails web forwards with a clear port-in-use error, because the PAC file routes browser traffic through SOCKS.
- Unavailable forwards are rechecked on the next reconnect or explicit retry, or on a periodic check if you choose Option A in Q1.

No live AWS, browser or OS elevation is required. Existing single-process SSH transport and PAC generation stay unchanged. Spec review has not run yet; all tests in the Test Plan are planned unit and workflow tests using local sockets and fakes. Acceptance authorizes breaking this spec into tasks and implementing it on a feature branch; shipping and merging remain separate approvals.

### Background

**Harm statement.** Any user running VS Code Remote-SSH alongside SSM Connect web forwards can hit a local port collision whenever VS Code auto-forwards a remote dev server port that matches a configured local forward. Today that takes down the SOCKS listener and every other routed site, with no recovery until the user finds and kills the colliding listener. The simplest alternative without code changes is documenting that users should disable VS Code auto-forwarding or manually pick non-overlapping ports; that loses to isolating busy forwards because VS Code auto-forwards dynamically and users cannot always predict collisions in advance.

Current state observed in source:

- `SSHArguments.webForwards` passes `-o ExitOnForwardFailure=yes` (`SSMConnectKit/Sources/SSMConnectWorkflow/SSHArguments.swift:43`) together with `-D 127.0.0.1:<socksPort>` (`SSHArguments.swift:46`) and one `-L 127.0.0.1:<localPort>:<remoteHost>:<remotePort>` per local forward (`SSHArguments.swift:47-49`).
- Both macOS (`SSMConnectKit/Sources/SSMConnectMacOS/SSHTunnel.swift:60`) and the cross-platform helper (`SSMConnectKit/Sources/SSMConnectHelperCore/ProcessAdapters.swift:53`) call `SSHArguments.webForwards` to build the single OpenSSH command.
- `WebForwardsStateMachine.establish` passes the full `WebForwardsConfiguration` straight into `tunnel.start` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:315-316`) with no pre-bind port probe and no per-forward availability state (`WebForwardsStateMachine.swift:8-16`).

## Scope

In:

- Pre-start local TCP bind probe on `127.0.0.1` for configured local forwards and the SOCKS port through a testable port-probing protocol in `SSMConnectWorkflow`.
- Best-effort owning-process lookup on macOS, Linux and Windows when a port is busy, degrading cleanly to name and port alone if process inspection is unavailable or denied.
- Filtering busy local forwards out of the `WebForwardsConfiguration` passed to `SSHArguments.webForwards`, while keeping `-o ExitOnForwardFailure=yes` so SOCKS and every selected free forward are still verified by OpenSSH.
- Exposing per-forward unavailable status (`name`, `localPort`, `reason`, optional `ownerProcess`) on `WebForwardsStateMachine` and in helper status payloads so the UI shows degraded forwards without marking web forwards `Error`.
- Rechecking unavailable forwards on reconnect or explicit restart (plus optional background recheck depending on Q1).

Out:

- Running a separate `ssh` process per local forward. Keeping one SSH session avoids multiplying SSM sessions, ephemeral keys and child processes.
- Killing or taking over the process that holds the colliding port.
- Automatically reassigning a colliding local forward to a different port, which would break bookmarked URLs and links.
- Persisting web forwards across app relaunches or changing transient reconnect retry limits (covered separately by [vhco-pro/ssm-connect#59](https://github.com/vhco-pro/ssm-connect/issues/59)).

## Design

### Port probing and process attribution

Add a `LocalPortProbing` protocol in `SSMConnectWorkflow` with a default platform implementation:

- `probe(port: Int) -> PortProbeResult` attempts a non-exclusive bind check on `127.0.0.1:<port>` (closing the probe socket immediately if free) and returns `.available` or `.inUse(ownerProcess: String?)`.
- Process lookup is strictly best-effort and unprivileged (for example `lsof` or `proc_pidinfo` on macOS/Linux, `GetExtendedTcpTable` on Windows). If lookup fails or returns nothing, `ownerProcess` is `nil` and the message still names the forward and port, such as `Dashboard (Local): port 4466 is already in use`.

### Filtering and SSH startup

In `WebForwardsStateMachine.establish` (`WebForwardsStateMachine.swift:247-318`):

1. If `configuration.socksPort` is configured, probe it first. If it is in use, throw a `WebForwardsError.portInUse` naming SOCKS and the port (plus owner process if known) before generating SSH keys or opening an SSM session.
2. Probe each entry in `configuration.localForwards`. Partition them into `availableForwards` and `unavailableForwards`.
3. If `configuration.socksPort == nil` and `availableForwards.isEmpty` (no SOCKS and every local forward is busy), fail with `WebForwardsError.portInUse` listing the busy forwards.
4. Otherwise pass a filtered `WebForwardsConfiguration` containing `socksPort` and `availableForwards` to `tunnel.start`, keeping `-o ExitOnForwardFailure=yes` in `SSHArguments.webForwards`. Record `unavailableForwards` on `WebForwardsStateMachine` and log one line per skipped forward.
5. On `stop()` or when all forwards become available on a subsequent connect, clear `unavailableForwards`.

### Partial failure, races and rollback

- **TOCTOU race between probe and `ssh` bind.** Another process can claim a free port after the probe closes its socket and before `ssh` binds. OpenSSH then exits due to `ExitOnForwardFailure=yes`. On that immediate exit, re-probe once: if a newly busy local forward is detected, drop it into `unavailableForwards` and retry startup once with the remaining forwards instead of failing SOCKS.
- **Concurrent configuration updates.** `WebForwardsStateMachine.apply` (`WebForwardsStateMachine.swift:69-91`) already defers transport changes into `pendingProfile` while `task != nil`; `unavailableForwards` is owned on `@MainActor` and cleared whenever `applyPendingConfiguration` restarts the tunnel.
- **Upgrade and rollback.** No persisted file format or profile schema changes. Rolling back restores the previous all-or-nothing bind behavior without migration.

## Acceptance Criteria

- [ ] AC-01: When one local forward port is already bound on `127.0.0.1` and the SOCKS port is free, starting web forwards enters `.on`, starts SOCKS and every other free local forward, and records the busy forward as unavailable with its name and port (and process name when available).
- [ ] AC-02: When the SOCKS port itself is already bound, starting web forwards fails before opening an SSM session and reports a clear error naming the SOCKS port.
- [ ] AC-03: When a profile has no SOCKS port and every configured local forward port is busy, starting web forwards fails and names the busy port(s).
- [ ] AC-04: When a port becomes busy between the initial probe and OpenSSH startup, a single re-probe isolates the newly busy forward and brings SOCKS and remaining forwards up without manual intervention.
- [ ] AC-05: Helper state snapshots expose unavailable forwards alongside the `on` web-forwards state so UI clients can display degraded forwards without showing web forwards as failed.
- [ ] AC-06: On reconnect or restart after the colliding port is freed, the previously unavailable forward is included in the SSH command and removed from the unavailable list.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | Unit/workflow test in `SSMConnectWorkflowTests` with a fake `LocalPortProbing` (and one real loopback `Socket` listener test) verifying `WebForwardsStateMachine` reaches `.on`, `SSHArguments` omits only the busy `-L` port while keeping `-D`, and `unavailableForwards` names the forward and port. |
| AC-02 | Workflow test where the SOCKS port probe returns `.inUse`, verifying `state == .error`, `errorMessage` names the port, and `ssm.startSSHSession` is not called. |
| AC-03 | Workflow test with `socksPort == nil` and all local forwards `.inUse`, verifying `.error` state and no SSH launch. |
| AC-04 | Workflow test where the first probe returns `.available`, the fake tunnel exits immediately, and the second probe returns `.inUse` for one forward, verifying one automatic retry succeeds with the remaining forwards. |
| AC-05 | Helper test in `SSMConnectHelperTests` verifying the serialized web-forwards status payload includes `unavailableForwards` while reporting `state: "on"`. |
| AC-06 | Workflow test where a reconnect occurs after the probe switches from `.inUse` to `.available`, verifying the forward is passed to `tunnel.start` and `unavailableForwards` is empty. |

## Tasks

None yet; written once the document is planned.

## Open Questions

### Q1: When should an unavailable local forward be rechecked while SOCKS is already running?

**Recommendation:** A. Recheck on reconnect or manual retry only, without restarting a healthy SSH tunnel in the background.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Recheck on reconnect or manual retry** | Zero disruption to active SOCKS browsing and open tabs; simple state machine with no background timer. | A freed local forward stays unavailable until the next reconnect or the user clicks Restart/Retry. |
| **B. Periodic background poll that restarts SSH when a port frees** | Freed forwards come back automatically without user action. | Restarting the single SSH process drops active SOCKS connections momentarily and adds a background timer. |

**Why this is yours:** Choosing between automatic restoration and avoiding mid-session SOCKS blips is a user-experience trade-off.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |

## Sources

- [vhco-pro/ssm-connect#60](https://github.com/vhco-pro/ssm-connect/issues/60): Problem statement, VS Code Remote-SSH port collision context and proposed behavior.
