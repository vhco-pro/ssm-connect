---
status: complete
status_description: "Implemented T1 to T4, verified by independent R-7 implementation review (7/7 criteria met, NO FINDINGS), and passed vh-adlc gate complete."
issue: https://github.com/vhco-pro/ssm-connect/issues/59
branch: feat/web-forwards-auto-recovery
goal: "Web forwards remember each profile's desired on/off state across relaunches, keep retrying transient startup and runtime failures with bounded backoff, and resume automatically after sign-in."
covers:
  - SSMConnectKit/Sources/SSMConnectDomain/
  - SSMConnectKit/Sources/SSMConnectWorkflow/
  - SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift
  - SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift
  - SSMConnectKit/Tests/SSMConnectWorkflowTests/
  - SSMConnectKit/Tests/SSMConnectHelperTests/
  - SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift
---

# Plan: Auto-restore and resilient retries for web forwards

Persist whether web forwards should be on per profile, restore them on app launch once signed in, and retry transient failures with capped exponential backoff instead of stopping permanently.

## Context

### Owner summary

Web forwards currently stop permanently after a single failed start or after 3 consecutive reconnect attempts, and nothing restores them after an app restart or reboot. On Windows, where SSM data channels occasionally drop mid-session, a user who relies on the routed browser has to notice the outage and manually click Start Web Forwards again.

This feature makes web forwards self-healing while respecting the user's explicit on/off choice:

- Each profile remembers whether the user last turned web forwards on or off, using the same per-profile key-value persistence pattern remote editor access already uses (`UserDefaults.standard` on macOS and `services.keyValues` in `HelperRuntime`).
- On an explicit app launch, profiles whose desired web-forwards state is on restore automatically once valid credentials are available; profiles left off never turn on by themselves, and launch restore never starts a stopped EC2 workstation (Q1: A, decided 2026-12-19).
- Transient failures on both initial startup and mid-session drops retry with exponential backoff capped at a 2-minute ceiling (an initializer parameter on `WebForwardsStateMachine`, not a persisted setting) instead of stopping after 1 failed start or 3 drops. The existing 30-minute `recoveryBudget` applies only to workstation readiness waits, not overnight transport retries.
- Configuration errors, key-push failures, refused permissions and terminated instances remain terminal and stop immediately in `Error`.
- Expired sign-in keeps `state == .starting` with `waitingForSignIn = true` (preserving shell compatibility), detects `.signInRequired` immediately without waiting 5 minutes, and resumes automatically after the next successful sign-in.
- Retry and sign-in status reuse the existing `recoveryMessage` / `errorMessage` properties (`web.recoveryMessage` and `web.error` in `HelperRuntime.details()`), and `followWeb(events)` (shared by `startWebForwards` and `applyWebChanges`) releases the `"web"` workflow lock once attempt 1 enters backoff or sign-in wait so `stopWebForwards` always works immediately.

No new external services or dependencies are added. Q1: A is folded into the document and awaiting final spec review on this baseline. All checks in the Test Plan are planned unit and workflow tests using fake timers and fake auth/tunnel providers. Acceptance authorizes task breakdown and implementation on a feature branch; shipping and merging remain separate approvals.

### Background

**Harm statement.** Users relying on routed web forwards lose browser access whenever a transient SSM channel break exhausts the 3-attempt budget, whenever an initial start hits a brief network blip, or after every app restart or reboot. The simplest alternative without code changes is asking users to manually restart web forwards from the tray menu; that loses to automatic restore and bounded-backoff retries because transient channel breaks occur repeatedly overnight and manual restarts interrupt browsing without adding safety.

Current state observed in source:

- `HelperRuntime` starts web forwards only on the explicit `startWebForwards` command (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:228-230`), which holds the `"web"` workflow lock inside `follow("web", ...)` (`HelperRuntime.swift:733-745`) while `state == .starting`, blocking `stopWebForwards` with `"busy"` (`SSMConnectKit/Sources/SSMConnectHelperProtocol/HelperSession.swift:108-109`). `appLaunch` restores editor access (`self.editor.onLaunch(explicit:)`) and does not touch web forwards (`HelperRuntime.swift:219-222`).
- `WebForwardsStateMachine` defaults `maxReconnectAttempts` to `3`, `reconnectBackoff` to `.seconds(5)` and `recoveryBudget` to 30 minutes (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:44-45`).
- In `WebForwardsStateMachine.run`, `reconnecting` starts `false` (`WebForwardsStateMachine.swift:173`). When an initial attempt throws, `!reconnecting` is true on line 234 (`WebForwardsStateMachine.swift:234`), so the state machine immediately transitions to `.error` and returns without retrying.
- `WebForwardsStateMachine.openBrowser` loops `while self.state == .starting` (`WebForwardsStateMachine.swift:103-106`), which would stall `isOpeningBrowser` during unbounded backoff or sign-in wait.
- `AuthorizationSession.startRequest(interactive: false)` sets `status = .signInRequired` without failing its waiters (`AuthorizationSession.swift:250-256`), so `refreshIfNeeded` inside `withStageTimeout(..., timeouts.authenticate)` (`WebForwardsStateMachine.swift:258-260`) waits 300 seconds (`ConnectionTimeouts.swift:6`) before timing out.
- `WebForwardsStateMachine` already exposes `recoveryMessage` and `errorMessage` (`WebForwardsStateMachine.swift:10,16`), emitted by `HelperRuntime.details()` as `"web.recoveryMessage"` and `"web.error"` (`HelperRuntime.swift:424-425`) and rendered by `MenuContentView.swift:169-174`.

## Scope

In:

- Persisting per-profile desired web-forwards state (`desiredOn: Bool`, default `false`) via a small store alongside `EditorRecoveryStore.swift`, injected with `UserDefaults.standard` in `MacOSWorkflow` and `services.keyValues` in `HelperRuntime`.
- Restoring web forwards in `appLaunch` (explicit launch) and macOS `AppLaunchHandler` when `profile.webForwards?.enabled == true` and `desiredOn == true`.
- Retrying transient failures on both initial connect and post-drop reconnect using exponential backoff (5s, 10s, 20s, 40s, 80s, capped at `maxReconnectBackoff = .seconds(120)` as an initializer parameter) while `desiredOn == true` and `settings.autoReconnect == true`, scoping `recoveryBudget` (30 minutes) strictly to workstation readiness waits.
- Preserving immediate terminal `.error` transitions for invalid configuration, `WebForwardsError.keyPushFailed`, non-`signInRequired` `AuthError` cases (such as `roleAccessDenied`), terminated instances, missing dependencies (`InstallationChange`, `CapabilityError`) and permission denials.
- Detecting `.signInRequired` and rejected/expired authorization immediately during non-interactive refresh, keeping `state == .starting` with `waitingForSignIn = true`, and automatically resuming via a sign-in completion hook on `AuthorizationSession`.
- Releasing `followWeb(events)`'s `"web"` workflow lock (shared by `startWebForwards` and `applyWebChanges`) and settling `openBrowser` as soon as attempt 1 enters backoff or sign-in wait, so `stopWebForwards` is never blocked as `"busy"`.
- Reusing `recoveryMessage` (`"web.recoveryMessage"`) and `errorMessage` (`"web.error"`) for retry/sign-in status and last error, plus `"web.waitingForSignIn"` in `HelperRuntime.details()`.

Out:

- Turning web forwards on automatically for profiles where the user never turned them on or explicitly clicked Stop.
- Adding a new `WebForwardsStateMachine.State` enum case or redesigning macOS/Windows/Linux tray menus beyond the existing `recoveryMessage` and `errorMessage` rendering.
- Changing editor Remote-SSH expiry behavior (tracked separately in [vhco-pro/ssm-connect#47](https://github.com/vhco-pro/ssm-connect/issues/47)).
- Isolating busy local forward ports (covered separately by [vhco-pro/ssm-connect#60](https://github.com/vhco-pro/ssm-connect/issues/60)).

## Design

### Desired-state persistence and launch restore

- Add `WebForwardsDesiredStateStore` alongside `EditorRecoveryStore.swift` in `SSMConnectWorkflow`, storing a per-profile boolean keyed by `profile.id`. Missing keys default to `false`, so upgrading from an earlier release never turns web forwards on unexpectedly. `MacOSWorkflow` (`MacOSWorkflow.swift:123-146`) injects `UserDefaults.standard` and `HelperRuntime` injects `services.keyValues`.
- `connect()` sets `desiredOn = true` and persists it; user `stop()` sets `desiredOn = false`, cancels `task`, and persists it. Internal teardown (such as switching profiles or applying pending config) cancels `task` without clearing the previous profile's persisted `desiredOn`.
- Add `onLaunch(explicit: Bool)` to `WebForwardsStateMachine`, registered with `AppLaunchHandler` and called from `HelperRuntime`'s `appLaunch` command (`HelperRuntime.swift:219-222`) alongside `editor.onLaunch`. When `explicit` is true, `profile.webForwards?.enabled == true`, and `desiredOn == true`, `onLaunch` calls `begin(recovering: true)` so launch restore uses `refreshIfNeeded` and never starts a stopped workstation (Q1: A).

### Retry loop, backoff and error classification

In `WebForwardsStateMachine.run` (`WebForwardsStateMachine.swift:172-245`):

- Add initializer parameter `maxReconnectBackoff: Duration = .seconds(120)` (not a persisted `AppSettings` field).
- Evaluate caught errors in `WebForwardsStateMachine.run` in this exact order:
  1. **Workstation readiness wait** (when `recovering` and `WorkstationRecoveryReadiness.isPending(error)`, including `EC2Error.noMatchingInstance` for `REBUILD-04` and `RemoteSSHError.workstationNotReady`): keeps the existing 30-minute `recoveryBudget` deadline and 15-second poll interval (preserving `REBUILD-09` in `WebForwardsStateMachineTests.swift:316-339`).
  2. **Sign-in wait** (`(error as? AuthError) == .signInRequired`, `(auth as? AuthorizationSession)?.status == .signInRequired`, or `platform.isRejectedAuthorization(error)`): keeps `state == .starting` with `waitingForSignIn = true` and awaits the next sign-in completion.
  3. **Terminal** (immediate `.error`, no retry): `WebForwardsError.invalidConfiguration`, `WebForwardsError.keyPushFailed`, all remaining `AuthError` cases (such as `roleAccessDenied`, `deviceAuthTimedOut`, `deviceAuthorizationFailed`, `missingRoleCredentials`), remaining `EC2Error` cases, remaining `RemoteSSHError` cases, `InstallationChange`, `CapabilityError`, and `platform.isPermissionDenied(error)`.
  4. **Transient retryable** (`WebForwardsError.sshNotReady` and other transport/network/timeout errors): retries on both attempt 1 and post-drop reconnects while `settings.autoReconnect` is true, using capped exponential backoff `min(reconnectBackoff * 2^(attempt-1), maxReconnectBackoff)` with no `recoveryBudget` deadline, resetting `attempt = 0` once `.on`.
- While in backoff, keep `state == .starting`, set `recoveryMessage` to the retry status (such as `Retrying in 20s after: <reason>`) and `errorMessage` to the last error's `localizedDescription`. Clear both on `.on` or `stop()`. `HelperRuntime.details()` continues emitting `"web.recoveryMessage"` and `"web.error"`, and adds `"web.waitingForSignIn"` (`"true"` or `"false"`).

### Workflow lock release and openBrowser settling

- Expose `isRetryingOrWaiting: Bool` (`waitingForSignIn || attempt > 0`) on `WebForwardsStateMachine`.
- `HelperRuntime.followWeb(events)` (shared by `startWebForwards` at `HelperRuntime.swift:733-745` and `applyWebChanges` at `HelperRuntime.swift:456-476`) exits `follow("web", ...)` as soon as `web.state == .on || web.state == .error || web.state == .off || web.isRetryingOrWaiting`, returning the current state and message and releasing the `"web"` workflow lock so `stopWebForwards` is never rejected with `"busy"`.
- `WebForwardsStateMachine.openBrowser` (`WebForwardsStateMachine.swift:103-106`) breaks out of its wait loop when `state != .starting || isRetryingOrWaiting`, surfacing `errorMessage ?? recoveryMessage` instead of keeping `isOpeningBrowser = true` during backoff or sign-in wait.

### Sign-in expiry and resume

- Update `AuthorizationSession` (`SSMConnectKit/Sources/SSMConnectWorkflow/AuthorizationSession.swift`) with:
  1. Immediate non-interactive failure when `startRequest(interactive: false)` sets `status = .signInRequired`, failing pending non-interactive waiters with `AuthError.signInRequired` immediately instead of hanging for `timeouts.authenticate` (300s).
  2. A lightweight sign-in completion observer hook (callback or `AsyncStream`) invoked on any transition of `AuthorizationSession.Status` to `.ready` (including interactive sign-in, `retry()` and `refreshIfNeeded`).
- When `WebForwardsStateMachine.run` catches sign-in required, it keeps `state = .starting`, sets `waitingForSignIn = true`, sets `recoveryMessage = "Waiting for sign-in to resume web forwards."`, and awaits the next sign-in completion event (or cancellation). On sign-in completion, it clears `waitingForSignIn`, resets `attempt = 0`, and retries immediately.

### Concurrency, partial failure and rollback

- **User stops during backoff or sign-in wait.** `stop()` cancels `task`, persists `desiredOn = false`, clears `waitingForSignIn`, `recoveryMessage` and `errorMessage`, and transitions immediately to `.off`.
- **Profile switch vs same-profile config edit.** `WebForwardsStateMachine.apply(profile:settings:)` (`WebForwardsStateMachine.swift:69-91`) stays synchronous. Same-profile transport edits while `.on` keep staging `pendingProfile`. On a profile switch (`profile.id != self.profile.id`), `apply` updates `self.profile` (and clears `pendingProfile`, `pacURL` and `boundTarget`) immediately, cancels the previous task without clearing the old profile's persisted `desiredOn`, and starts a cancellation-tracked handoff task that awaits the previous task's exit before calling `begin(recovering: true)` only if the switched-to profile is still active, enabled and has `desiredOn == true`.
- **Upgrade and rollback.** New desired-state key defaults to `false` on upgrade; rolling back ignores the stored key safely without corrupting existing settings.

## Acceptance Criteria

- [x] AC-01: Turning web forwards on persists `desiredOn = true` for that profile; calling `onLaunch(explicit: true)` on a fresh state machine restores web forwards automatically without starting a stopped EC2 workstation.
      Evidence: Full `swift test --package-path SSMConnectKit` passed (exit 0), including `launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation` and `appLaunchRestoresWebForwardsWhenDesiredOn` verifying persisted `desiredOn = true`, automatic restore on `appLaunch(explicit: true)`, and zero `ec2.startInstance` calls for stopped workstations.
- [x] AC-02: Turning web forwards off persists `desiredOn = false`; calling `onLaunch(explicit: true)` leaves web forwards `.off` with no auth or tunnel calls.
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests), including `launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation` verifying `stop()` persists `desiredOn = false` and `onLaunch(explicit: true)` stays `.off` with zero tunnel/auth calls.
- [x] AC-03: A transient failure on attempt 1 retries with exponential backoff capped at `maxReconnectBackoff` instead of stopping in `.error`, and reaches `.on` once the failure clears.
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests), including `transientFailureAndRepeatedDropsUseCappedExponentialBackoffAndResetAfterOn` verifying attempt-1 `sshNotReady` retries after `reconnectBackoff` and reaches `.on`.
- [x] AC-04: Repeated transient drops past 3 consecutive failures continue retrying with capped backoff (unbounded by `recoveryBudget`), reset the backoff delay after `.on`, and keep `recoveryBudget` enforced on workstation readiness waits (`REBUILD-09`).
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests), including 6 consecutive drops with capped backoff `[5, 10, 20, 40, 60, 60]` resetting to `[5, 10]` after `.on` and `REBUILD-09` passing in 0.581s.
- [x] AC-05: Terminal failures (`WebForwardsError.invalidConfiguration`, `WebForwardsError.keyPushFailed`, permission denied, `CapabilityError`, `EC2Error.instanceTerminated`) stop immediately in `.error` with zero retry sleeps.
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests), including `terminalErrorsDoNotRetry` verifying immediate `.error` and zero sleeps across all terminal errors (plus `portInUse`).
- [x] AC-06: When sign-in expires during non-interactive refresh, web forwards enter `waitingForSignIn` immediately (without waiting `timeouts.authenticate`) and resume automatically after `AuthorizationSession` completes sign-in.
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests), including `signInExpiryWaitsAndResumesOnReady` verifying immediate `waitingForSignIn` (< 5s vs 300s timeout) and automatic resume to `.on` once `AuthorizationSession` transitions to `.ready`.
- [x] AC-07: While retrying or waiting for sign-in, `recoveryMessage` / `errorMessage` (`web.recoveryMessage` / `web.error` / `web.waitingForSignIn`) expose the status, `openBrowser` settles without hanging, and `HelperRuntime` accepts `stopWebForwards` without returning `"busy"`.
      Evidence: Full `swift test --package-path SSMConnectKit` passed (exit 0) and `node scripts/check-macos-parity.mjs` passed (103 controls), including `openBrowserSettlesAndProfileSwitchPreservesDesiredState` and `stopWebForwardsSucceedsDuringBackoff` verifying `web.recoveryMessage`/`web.error`/`web.waitingForSignIn`, `openBrowser` settling, profile-switch `desiredOn` preservation, and `stopWebForwards` succeeding without `"busy"`.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | Workflow and helper tests verifying `connect()` persists desired state, a fresh `WebForwardsStateMachine` / `HelperRuntime` receiving `appLaunch(explicit: true)` enters `.on` when the workstation is running, and never calls `ec2.startInstance` when the workstation is stopped. |
| AC-02 | Workflow test verifying `stop()` clears desired state and subsequent `onLaunch(explicit: true)` stays `.off` with zero auth or tunnel calls. |
| AC-03 | Workflow test with a fake `sleep` recorder where attempt 1 fails with `WebForwardsError.sshNotReady` and attempt 2 succeeds, verifying `.on` is reached and the recorded delay equals `reconnectBackoff`. |
| AC-04 | Workflow test simulating 6 consecutive transient failures followed by success (verifying exponential delays capped at `maxReconnectBackoff` and reset after `.on`) plus existing `REBUILD-09` verifying `recoveryBudget` still bounds workstation readiness waits. |
| AC-05 | Table-driven workflow test covering `invalidConfiguration`, `keyPushFailed` (`permissionError`), `CapabilityError` and `EC2Error.instanceTerminated`, verifying immediate `.error` and zero `sleep` calls. |
| AC-06 | Workflow test with `AuthorizationSession` reporting `.signInRequired` on non-interactive refresh (verifying immediate transition to `waitingForSignIn` well under `timeouts.authenticate`) followed by sign-in completion resuming to `.on`. |
| AC-07 | Helper test in `SSMConnectHelperTests` sending `startWebForwards` into backoff and immediately sending `stopWebForwards` (verifying no `"busy"` rejection and `.off` state), plus workflow tests verifying `recoveryMessage`, `errorMessage`, `waitingForSignIn`, `openBrowser` settling, and profile-switch preservation of the old profile's `desiredOn`. |

## Tasks

- [x] T1 `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift` - add failing workflow tests for desired-state persistence and launch restore without starting stopped workstations, attempt-1 and unbounded capped exponential backoff, terminal error classification (preserving `portInUse` and `keyPushFailed`), immediate `.signInRequired` detection and `.ready` resume, `openBrowser` settling during backoff, and synchronous profile-switch handoff preserving old `desiredOn`; fails before auto-recovery exists (AC-01, AC-02, AC-03, AC-04, AC-05, AC-06, AC-07)
      Evidence: `swift test --package-path SSMConnectKit --filter launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation` failed to build (`cannot find 'WebForwardsDesiredStateStore' in scope`) before T2 implementation.
- [x] T2 `SSMConnectKit/Sources/SSMConnectWorkflow/`, `SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift` - add `WebForwardsDesiredStateStore`, `onLaunch(explicit:)`, capped exponential backoff (`maxReconnectBackoff = .seconds(120)`), ordered error classification (readiness -> sign-in wait -> terminal -> transient), `AuthorizationSession` immediate non-interactive `.signInRequired` failure + `.ready` observer, `waitingForSignIn`/`isRetryingOrWaiting`, `openBrowser` settling, synchronous profile-switch handoff (clearing `unavailableForwards` without clearing old `desiredOn`), and macOS `UserDefaults.standard` wiring; T1 and `WebForwardsStateMachineTests` pass (AC-01, AC-02, AC-03, AC-04, AC-05, AC-06, AC-07)
      Evidence: `swift test --package-path SSMConnectKit --filter "WebForwardsStateMachineTests|AuthorizationSessionTests"` passed (40/40 tests in 2 suites).
- [x] T3 `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - add failing helper tests for `appLaunch` restoring web forwards when `desiredOn == true`, `"web.waitingForSignIn"` in `details()`, and `stopWebForwards` succeeding without `"busy"` while `startWebForwards` or `applyWebChanges` is retrying; fails before helper integration exists (AC-01, AC-07)
      Evidence: `swift test --package-path SSMConnectKit --filter appLaunchRestoresWebForwardsWhenDesiredOn` failed as expected before T4 (`f2.runtime.web.state == .on` was `.off`, `details()["web.waitingForSignIn"]` was `nil`).
- [x] T4 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift` - wire `services.keyValues` desired-state store, call `web.onLaunch(explicit:)` in `appLaunch`, emit `"web.waitingForSignIn"` in `details()`, and release `"web"` workflow lock in `followWeb(events)` on `web.isRetryingOrWaiting`; T3 and full `SSMConnectKit` tests pass (AC-01, AC-07)
      Evidence: Full `swift test --package-path SSMConnectKit` passed (exit 0) and `node scripts/check-macos-parity.mjs` passed (103 controls).

## Open Questions

None. (Q1 settled 2026-12-19: Option A - never start a stopped EC2 workstation on launch restore; wait without starting it.)

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-18 | R-1 | spec | `c66179b` | unknown | procedural | 4 blocking, 3 should-fix; model identity not attested |
| 2026-12-18 | R-2 | spec | `d68f020` | unknown | procedural | 1 blocking, 2 should-fix, 1 nit; model identity not attested |
| 2026-12-18 | R-3 | spec | `7add2a2` | unknown | procedural | NO FINDINGS; model identity not attested |
| 2026-12-19 | R-4 | spec | `23595ff` | unknown | procedural | 1 blocking (malformed acceptance row), 1 nit; model identity not attested |
| 2026-12-19 | R-5 | spec | `e80aecf` | unknown | procedural | NO FINDINGS; model identity not attested |
| 2026-12-19 | R-5 | spec | `e80aecf` | n/a | n/a | accepted by owner |
| 2026-12-19 | R-6 | spec | `05fc23c` | unknown | procedural | 0 blocking, 2 should-fix, 1 nit (drift re-review after #67); model identity not attested |
| 2026-12-19 | R-7 | implementation | `e0e15e7` | unknown | procedural | 7/7 met (AC-01..AC-07), NO FINDINGS; model identity not attested |

### R-1

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design (Retry loop and backoff), Acceptance Criteria (AC-07), Test Plan (AC-07)
EVIDENCE: `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:228-231` registers both `startWebForwards` and `stopWebForwards` on workflow `"web"`, and `startWebForwards` (`HelperRuntime.swift:733-745`) stays inside `follow("web", ...)` until `web.state` is `.on` or `.error`. `SSMConnectKit/Sources/SSMConnectHelperProtocol/HelperSession.swift:108-109` rejects any second command on the same workflow with `"busy": "Another web action is in progress."`. Because `windows/src/SSMConnect.App/Shell/ParityControls.g.cs:24` and `ShellController.cs:253` send `stopWebForwards` (with no `CancelWorkflow`) when `web.state` is `"Starting"`, retrying indefinitely on attempt 1 or waiting for sign-in leaves `"web"` busy and blocks `stopWebForwards`. Similarly, `WebForwardsStateMachine.openBrowser` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:103-106`) loops `while self.state == .starting`, leaving `isOpeningBrowser` stuck true during backoff or sign-in wait.
PROPOSAL: Specify how `startWebForwards` and `openBrowser` settle or cancel when attempt 1 enters backoff or sign-in wait so `stopWebForwards` is never rejected as busy on Windows or Linux, and add a helper test to the AC-07 Test Plan row that sends `stopWebForwards` while `startWebForwards` is retrying.

FINDING: F-02
KIND: factual
SEVERITY: blocking
WHERE: Design (Sign-in expiry and resume), Acceptance Criteria (AC-06), Test Plan (AC-06)
EVIDENCE: `WebForwardsStateMachine.establish(recovering: true)` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:258-260`) calls `auth.refreshIfNeeded(profile: profile)` inside `withStageTimeout("Web forwards sign-in", timeouts.authenticate)` where `timeouts.authenticate` is 300 seconds (`ConnectionTimeouts.swift:6`). When `auth` is `AuthorizationSession` starting from `.idle` and the cached token is expired, `AuthorizationSession.startRequest(interactive: false)` (`AuthorizationSession.swift:250-256`) sets `status = .signInRequired` without failing its waiters, so `refreshIfNeeded` hangs for 5 minutes until `StageTimeoutError` fires. `AuthorizationSession` also has no sign-in completion subscription hook today, and Design leaves the state representation unresolved ("a distinct waiting state (or `.starting` with `waitingForSignIn = true`...)"), whereas adding a new `State` case would break the `state == .on || state == .starting` checks in `MenuContentView.swift:175`, `ShellController.cs:126,253`, and `linux/src/shell_controller.cpp:287,347`.
PROPOSAL: Specify how `WebForwardsStateMachine` detects `.signInRequired` immediately during `refreshIfNeeded` without waiting 5 minutes, define the sign-in completion callback or stream on `AuthorizationSession`, and commit to keeping `state == .starting` with a `waitingForSignIn` flag (or include updating all three shells if a new `State` case is added).

FINDING: F-03
KIND: factual
SEVERITY: blocking
WHERE: Open Questions (Q1), Scope (Out), Acceptance Criteria (AC-01), Test Plan (AC-01)
EVIDENCE: Q1's heading asks "Should launch restore wait indefinitely for a stopped workstation, or pause until the user starts it?", but its options table offers "A. Never start a stopped workstation on launch restore" vs "B. Auto-start the workstation on launch restore". Scope Out ("Starting a stopped EC2 workstation during background launch restore or reconnect"), AC-01 ("without starting a stopped workstation"), and the Test Plan for AC-01 ("never calls `ec2.startInstance` when the workstation is stopped") already forbid Option B.
PROPOSAL: Rewrite Q1 so its heading, recommendation, and options table ask one consistent question, and remove any prejudgement of that choice from Scope, AC-01, and the Test Plan until the owner decides.

FINDING: F-04
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter (covers), Design (Desired-state persistence and launch restore, Sign-in expiry and resume)
EVIDENCE: `covers` lists only `SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift` inside `SSMConnectWorkflow`, omitting `AuthorizationSession.swift` (needed for sign-in completion notifications) and any new desired-state store file alongside `EditorRecoveryStore.swift`. It also omits `SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift` (lines 123-146), where macOS constructs `WebForwardsStateMachine` and must inject `UserDefaults.standard` as `RemoteDevelopmentStateMachine` does on line 153, and omits `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift`, where the existing `WebForwardsStateMachine` tests live.
PROPOSAL: Update `covers` to include `SSMConnectKit/Sources/SSMConnectWorkflow/`, `SSMConnectKit/Sources/SSMConnectKit/App/MacOSWorkflow.swift`, and `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift`, and note in Design that macOS injects `UserDefaults.standard` while `HelperRuntime` injects `services.keyValues`.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Design (Retry loop and backoff), Context (Background)
EVIDENCE: `WebForwardsStateMachine.run` (`WebForwardsStateMachine.swift:176,189-195,215,220,234`) applies a 30-minute `recoveryBudget` deadline to all recovery loops, which stops overnight transient retries after 30 minutes, while removing `deadline` completely would break the existing `REBUILD-09` test (`WebForwardsStateMachineTests.swift:316-339`). In addition, `terminal` (`WebForwardsStateMachine.swift:229-233`) does not currently include `WebForwardsError.invalidConfiguration` or `WebForwardsError.keyPushFailed`; removing `!reconnecting` on line 234 without classifying `WebForwardsError.keyPushFailed` causes the existing `permissionError` test (`WebForwardsStateMachineTests.swift:45,192-206`) to retry forever instead of entering `.error`.
PROPOSAL: State explicitly that `recoveryBudget` scopes only workstation readiness waits (`WorkstationRecoveryReadiness.isPending(error)`) rather than transient transport retries, and list which `WebForwardsError` and `AuthError` cases are terminal, retryable, or sign-in-wait.

FINDING: F-06
KIND: factual
SEVERITY: should-fix
WHERE: Design (Concurrency, partial failure and rollback)
EVIDENCE: Design states that `apply(profile:settings:)` updates the active profile, cancels any in-flight retry for the previous profile, and restores the new profile if `desiredOn == true`. In `WebForwardsStateMachine.swift:69-91`, `apply(profile:settings:)` currently stages `pendingProfile` whenever `task != nil` (both `.on` and `.starting`) and returns without updating `self.profile`. In `applyPendingConfiguration()` (`WebForwardsStateMachine.swift:120-129`), calling `stop()` before switching `self.profile` would clear the old profile's persisted `desiredOn`, and calling `begin(recovering: true)` immediately after `task?.cancel()` is dropped by `guard task == nil` (`WebForwardsStateMachine.swift:137`) because task cleanup is asynchronous.
PROPOSAL: Separate profile switches (`profile.id != self.profile.id`) from same-profile config edits (preserving `pendingProfile` while `.on`), keep user `stop()` distinct from internal teardown so switching profiles does not clear the old profile's `desiredOn`, and specify how the new profile waits for the cancelled task to exit before starting.

FINDING: F-07
KIND: factual
SEVERITY: should-fix
WHERE: Context (Owner summary), Scope (In), Design (Retry loop and backoff), Acceptance Criteria (AC-07), Test Plan (AC-07)
EVIDENCE: `WebForwardsStateMachine` already exposes `recoveryMessage` and `errorMessage` (`WebForwardsStateMachine.swift:10,16`), `HelperRuntime.details()` already emits `web.recoveryMessage` and `web.error` (`HelperRuntime.swift:424-425`), and `SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift:169-174` renders those properties. The spec introduces `retryMessage`, `lastErrorMessage`, and retry attempt count without specifying whether they replace or supplement existing fields, without naming the exact `HelperRuntime.details()` keys, and without placing `MenuContentView.swift` or the Windows/Linux shells in Scope or `covers` even though Owner summary and Design say the menu displays them. Owner summary also calls the 2-minute backoff ceiling "configurable" without stating whether it is an initializer parameter or a persisted `AppSettings` field.
PROPOSAL: Name the exact properties on `WebForwardsStateMachine` and keys in `HelperRuntime.details()` (either reusing `recoveryMessage` and `errorMessage` or explicitly scoping UI updates), and state whether `maxBackoff` is an initializer parameter only or an `AppSettings` field.

### R-2

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Scope (In), Design (Retry loop, backoff and error classification)
EVIDENCE: Traces to the R-1 F-05 revision. Design lists `platform.isRejectedAuthorization(error)` under Terminal (`docs/specs/web-forwards-auto-recovery.md:83`) above Sign-in wait (line 84), and Scope (In) (line 57) also classifies rejected authorization as terminal. In `SSMConnectKit/Sources/SSMConnectAWS/ClientAuthProvider.swift:159-165`, `ClientAuthProvider.isRejectedAuthorization(_:)` returns `true` for `AuthError.signInRequired` and expired-token `AWSServiceError` values, so evaluating Terminal as written sends `AuthError.signInRequired` into `.error` instead of `waitingForSignIn` and breaks AC-06. In addition, line 83 removes `error is AuthError` from Terminal while `ClientAuthProvider.isPermissionDenied(_:)` (`ClientAuthProvider.swift:167-170`) checks only `AWSServiceError`, leaving `AuthError.roleAccessDenied` (and `deviceAuthTimedOut`, `deviceAuthorizationFailed`, `missingRoleCredentials`) to fall through to transient retries. Line 83 also lists `EC2Error` as Terminal without noting the `WorkstationRecoveryReadiness.isPending(error)` exception for `EC2Error.noMatchingInstance` (`SSMConnectKit/Sources/SSMConnectWorkflow/EditorRecoveryStore.swift:17`), which `REBUILD-04` (`SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift:270-293`) requires.
PROPOSAL: Specify the exact evaluation order in `WebForwardsStateMachine.run`: check `WorkstationRecoveryReadiness.isPending(error)` (including `EC2Error.noMatchingInstance`) first when `recovering`, then Sign-in wait (`(error as? AuthError) == .signInRequired`, `(auth as? AuthorizationSession)?.status == .signInRequired`, or `platform.isRejectedAuthorization(error)`), then Terminal (including non-`signInRequired` `AuthError` cases such as `roleAccessDenied`, plus `invalidConfiguration`, `keyPushFailed`, `EC2Error`, `RemoteSSHError`, `InstallationChange`, `CapabilityError`, and `platform.isPermissionDenied(error)`), and treat remaining errors as transient retryable. Update Scope (In) to match.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context (Owner summary), Scope (In), Design (Workflow lock release and openBrowser settling)
EVIDENCE: Traces to the R-1 F-01 revision. Owner summary (line 33), Scope (In) (line 59), and Design (line 92) specify exiting `follow("web", ...)` on `web.isRetryingOrWaiting` only for `HelperRuntime.startWebForwards` (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:733-745`). `HelperRuntime.applyWebChanges` (`HelperRuntime.swift:456-476`) calls `followWeb(events)` on the same `"web"` workflow and only exits on `.on`, `.error`, or `.off`, so entering backoff or sign-in wait after applying pending changes still holds the `"web"` workflow lock and rejects `stopWebForwards` with `"busy"`.
PROPOSAL: Apply the same `web.isRetryingOrWaiting` exit condition to `followWeb(events)` (shared by both `startWebForwards` and `applyWebChanges`) so neither command holds the `"web"` workflow lock during backoff or sign-in wait.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design (Concurrency, partial failure and rollback)
EVIDENCE: Traces to the R-1 F-06 revision. Design (line 105) states that on a profile switch (`profile.id != self.profile.id`), `WebForwardsStateMachine.apply(profile:settings:)` "tears down the previous profile's task without clearing its persisted `desiredOn`, awaits `task?.value` before starting, switches `self.profile`, and if the new profile has `desiredOn == true` and `webForwards?.enabled == true`, starts it with `begin(recovering: true)`." In `SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:69`, `apply(profile:settings:)` is a synchronous `public func` called synchronously from `HelperRuntime.swift:669` and `MenuContentView.swift:288`. It cannot await `task?.value` before updating `self.profile` without changing its public signature to `async` or leaving `self.profile` stale until an unstructured task finishes, which would also allow rapid profile switches to race.
PROPOSAL: Specify that `apply(profile:settings:)` stays synchronous, updates `self.profile` (and clears `pendingProfile`, `pacURL`, and `boundTarget`) immediately, cancels the previous task without clearing the old profile's `desiredOn`, and starts a cancellation-tracked handoff task that awaits the previous task's exit before calling `begin(recovering: true)` only if the target profile is still active.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Design (Sign-in expiry and resume)
EVIDENCE: Traces to the R-1 F-02 revision. Design (line 99) states that the `AuthorizationSession` observer hook is invoked "whenever interactive sign-in transitions to `.signedIn`." In `SSMConnectKit/Sources/SSMConnectWorkflow/AuthorizationSession.swift:7-10,243`, `AuthorizationSession.Status` has no `.signedIn` case; the signed-in state is `.ready`, which is also reached by `retry()` or `refreshIfNeeded`.
PROPOSAL: Replace `.signedIn` with `.ready` and note that the observer fires on any transition to `.ready` (including interactive sign-in and manual retry).

### R-3

NO FINDINGS

### R-4

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Review Log
EVIDENCE: Traces to the `7add2a2` to `23595ff` revision. Running `vh-adlc lint docs/specs/web-forwards-auto-recovery.md` at `23595ff` fails with `id-duplicate: review R-3 has more than one Review Log row` on line 145 (`| 2026-12-19 | R-3 | spec | \`c9ebade\` | n/a | n/a | accepted by owner (Q1: A) |`), and `vh-adlc gate planned` fails with `accepted: there is no acceptance row` and `spec_review_fresh: the latest spec review is stale: baseline-changed`. Under `conventions/feature-documents.md:188-190,251-256,298,347`, an acceptance row must have `Outcome` set to exact `accepted by owner` (not `accepted by owner (Q1: A)`) and must name a clean spec review whose commit matches the current normative baseline (`23595ff` changed Design, Acceptance Criteria, and Test Plan to fold Q1: A, whereas R-3 reviewed `7add2a2` and line 145 cites `c9ebade`).
PROPOSAL: Remove the malformed `R-3` row on line 145, record a clean spec review for the Q1-folded normative baseline, and then append an acceptance row naming that review with `Outcome` set to exact `accepted by owner`.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Frontmatter (status_description), Context (Owner summary)
EVIDENCE: Traces to the `7add2a2` to `23595ff` revision. Frontmatter `status_description` (`docs/specs/web-forwards-auto-recovery.md:3`) still reads `"Reviewed draft for #59 (R-3 clean, NO FINDINGS); ready for owner acceptance and Q1."` even though Q1 was settled and folded into the document on line 136 (`None. (Q1 settled 2026-12-19: Option A...)`). Owner summary (`docs/specs/web-forwards-auto-recovery.md:35`) also reports only the pre-fold `R-3` review at `7add2a2`.
PROPOSAL: Update `status_description` and the Owner summary validation sentence to reflect that Q1: A is folded and state the current review status.

### R-5

NO FINDINGS

### R-6

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Scope (In), Design (Retry loop, backoff and error classification)
EVIDENCE: Commit `05fc23c` added `WebForwardsError.portInUse` (`SSMConnectKit/Sources/SSMConnectWorkflow/SSHAccess.swift:6`) and classified it as terminal in `WebForwardsStateMachine.run` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:234-240`), verified by `busySocksPortFailsBeforeAWS`, `allLocalForwardsBusyFailsBeforeAWS`, and `busySocksPortTerminalOnAutoReconnect` (`SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift:542-593, 722-751`). Scope (In) (`docs/specs/web-forwards-auto-recovery.md:57`) and Design step 3 (`docs/specs/web-forwards-auto-recovery.md:85`) enumerate the exact terminal error list without `WebForwardsError.portInUse`, so following step 3 literally drops `isPortInUse` and sends `portInUse` into step 4 transient retries.
PROPOSAL: Add `WebForwardsError.portInUse` to the Terminal list in Design step 3 and Scope (In) so the error-classification rewrite preserves port-isolation behavior.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design (Concurrency, partial failure and rollback)
EVIDENCE: Commit `05fc23c` added `unavailableForwards` on `WebForwardsStateMachine` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:17`), which is cleared in `stop()` (`WebForwardsStateMachine.swift:157`) and read by `HelperRuntime.details()` (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:431`) and `MenuContentView.localForwardRows(for:)` (`SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift:357-368`) even when `state == .off`. Design (`docs/specs/web-forwards-auto-recovery.md:105`) clears only `pendingProfile`, `pacURL`, and `boundTarget` on a profile switch (`profile.id != self.profile.id`), leaving the previous profile's `unavailableForwards` populated when switching to a profile with `desiredOn == false`.
PROPOSAL: Clear `unavailableForwards` alongside `pendingProfile`, `pacURL`, and `boundTarget` during a profile switch in `apply(profile:settings:)`.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Context (Background), Design (Desired-state persistence and launch restore, Retry loop, backoff and error classification, Workflow lock release and openBrowser settling, Concurrency, partial failure and rollback)
EVIDENCE: Commit `05fc23c` shifted cited line numbers in `WebForwardsStateMachine.swift` (now lines 47-48, 73-95, 107-110, 177-255, and 273-275), `HelperRuntime.swift` (now lines 223-226, 232-235, 428-429, 461-481, and 741-753), and `MacOSWorkflow.swift` (now lines 132-158). None of the shifts change the cited symbols or behavior.
PROPOSAL: Update the shifted `file:line` citations when the document is next edited.

### R-7

CRITERION: AC-01 Turning web forwards on persists `desiredOn = true` for that profile; calling `onLaunch(explicit: true)` on a fresh state machine restores web forwards automatically without starting a stopped EC2 workstation.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; 418 tests across 49 suites passed, including `launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation` in 1.024s and `appLaunchRestoresWebForwardsWhenDesiredOn` in 0.239s) plus source inspection of `WebForwardsDesiredStateStore.swift`, `WebForwardsStateMachine.swift:173-183,421-422`, `MacOSWorkflow.swift:136`, and `HelperRuntime.swift:138,224-226`, `SSMConnectKit` at `e0e15e7`, confirmed `connect()` persists `desiredOn = true`, `onLaunch(explicit: true)` restores running workstations automatically via `begin(recovering: true)` and never calls `ec2.startInstance` (`startCount == 0`) on stopped workstations, tested with fake AWS/SSH providers.

CRITERION: AC-02 Turning web forwards off persists `desiredOn = false`; calling `onLaunch(explicit: true)` leaves web forwards `.off` with no auth or tunnel calls.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation` passed in 1.024s and `appLaunchRestoresWebForwardsWhenDesiredOn` passed in 0.239s) plus source inspection of `WebForwardsStateMachine.swift:173-177,211-214`, `SSMConnectKit` at `e0e15e7`, confirmed `stop()` clears `desiredOn` and `onLaunch(explicit: true)` returns early before `begin(recovering: true)`, leaving `state == .off` with `ec2AfterStop.resolveCount == 0` and `f3.ssh.started.isEmpty`, unit tests do not directly assert an auth call counter on `web3` though early return before task creation makes auth and tunnel calls impossible.

CRITERION: AC-03 A transient failure on attempt 1 retries with exponential backoff capped at `maxReconnectBackoff` instead of stopping in `.error`, and reaches `.on` once the failure clears.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `exponentialBackoffRetriesAttemptOneAndResetsAfterSuccess` passed in 0.936s) plus source inspection of `WebForwardsStateMachine.swift:360-384`, `SSMConnectKit` at `e0e15e7`, confirmed attempt-1 `WebForwardsError.sshNotReady` enters exponential backoff capped at `maxReconnectBackoff` (`.seconds(120)`) with recorded delays `[5s, 10s, 20s, 40s, 80s, 120s]` and reaches `.on` when the failure clears, verified with injected fake `sleep` recorder.

CRITERION: AC-04 Repeated transient drops past 3 consecutive failures continue retrying with capped backoff (unbounded by `recoveryBudget`), reset the backoff delay after `.on`, and keep `recoveryBudget` enforced on workstation readiness waits (`REBUILD-09`).
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `exponentialBackoffRetriesAttemptOneAndResetsAfterSuccess` passed in 0.936s and `REBUILD-09: Native readiness recovery is bounded and never starts a stopped workstation` with 2 test cases passed in 1.056s) plus source inspection of `WebForwardsStateMachine.swift:263-266,279-285,293-304,361-366`, `SSMConnectKit` at `e0e15e7`, confirmed 6 consecutive transient failures retry past 3 attempts without `recoveryBudget` enforcement, reset `attempt = 0` on `.on` (post-drop delays `[5s, 10s]`), and keep `recoveryBudget` enforced on readiness waits, verified with fake `sleep` and fake clock budget.

CRITERION: AC-05 Terminal failures (`WebForwardsError.invalidConfiguration`, `WebForwardsError.keyPushFailed`, permission denied, `CapabilityError`, `EC2Error.instanceTerminated`) stop immediately in `.error` with zero retry sleeps.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `terminalErrorsDoNotRetry` passed in 0.941s and `permissionError` passed) plus source inspection of `WebForwardsStateMachine.swift:336-358`, `SSMConnectKit` at `e0e15e7`, confirmed immediate `.error` transition with zero retry sleeps for `invalidConfiguration`, `keyPushFailed`, `portInUse`, `AuthError.roleAccessDenied`, `CapabilityError.missing(.sessionManagerPlugin)`, `EC2Error.instanceTerminated`, and `platform.isPermissionDenied(error)`, `terminalErrorsDoNotRetry` tests `AuthError.roleAccessDenied` and `keyPushFailed` rather than a separate `AWSServiceError` permission-denied case though `platform.isPermissionDenied(error)` is checked directly in `terminal`.

CRITERION: AC-06 When sign-in expires during non-interactive refresh, web forwards enter `waitingForSignIn` immediately (without waiting `timeouts.authenticate`) and resume automatically after `AuthorizationSession` completes sign-in.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `signInExpiryWaitsAndResumesOnReady` passed in 0.922s) plus source inspection of `AuthorizationSession.swift:93-103,111-116,257-273,320-335` and `WebForwardsStateMachine.swift:306-334`, `SSMConnectKit` at `e0e15e7`, confirmed non-interactive refresh fails waiters immediately with `AuthError.signInRequired`, `WebForwardsStateMachine` sets `waitingForSignIn = true` in under 5s (vs 300s `timeouts.authenticate`), and resumes to `.on` once `AuthorizationSession` transitions to `.ready`, tested with `SignInGatedAuthProvider`.

CRITERION: AC-07 While retrying or waiting for sign-in, `recoveryMessage` / `errorMessage` (`web.recoveryMessage` / `web.error` / `web.waitingForSignIn`) expose the status, `openBrowser` settles without hanging, and `HelperRuntime` accepts `stopWebForwards` without returning `"busy"`.
VERDICT: met
EVIDENCE: `/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --package-path SSMConnectKit` (exit 0; `openBrowserSettlesAndProfileSwitchPreservesDesiredState` passed in 0.921s and `stopWebForwardsSucceedsDuringBackoff` passed in 0.076s) and `node /Users/michielvh/code/ssm-connect/scripts/check-macos-parity.mjs` (exit 0; `macOS parity: 103 controls, all in the inventory`) plus source inspection of `WebForwardsStateMachine.swift:20,86-112,145-152,311-314,368-370` and `HelperRuntime.swift:430-432,464-490,750-753`, `SSMConnectKit` at `e0e15e7`, confirmed status keys are emitted, `openBrowser` settles on `isRetryingOrWaiting`, profile switch preserves old `desiredOn` and clears `unavailableForwards`, and `stopWebForwards` succeeds without `"busy"` while `followWeb` exits on `isRetryingOrWaiting`, `applyWebChanges` shares `followWeb(events)` by code inspection while the helper test exercises `startWebForwards`.

NO FINDINGS

## Sources

- [vhco-pro/ssm-connect#59](https://github.com/vhco-pro/ssm-connect/issues/59): Problem statement, Windows channel-break observations and proposed recovery behavior.
