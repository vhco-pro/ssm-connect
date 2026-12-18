---
status: draft
status_description: "Initial draft for #59; pending spec review and owner decisions."
issue: https://github.com/vhco-pro/ssm-connect/issues/59
goal: "Web forwards remember each profile's desired on/off state across relaunches, keep retrying transient startup and runtime failures with bounded backoff, and resume automatically after sign-in."
covers:
  - SSMConnectKit/Sources/SSMConnectDomain/
  - SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift
  - SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift
  - SSMConnectKit/Tests/SSMConnectWorkflowTests/
  - SSMConnectKit/Tests/SSMConnectHelperTests/
---

# Plan: Auto-restore and resilient retries for web forwards

Persist whether web forwards should be on per profile, restore them on app launch once signed in, and retry transient failures with capped exponential backoff instead of stopping permanently.

## Context

### Owner summary

Web forwards currently stop permanently after a single failed start or after 3 consecutive reconnect attempts, and nothing restores them after an app restart or reboot. On Windows, where SSM data channels occasionally drop mid-session, a user who relies on the routed browser has to notice the outage and manually click Start Web Forwards again.

This feature makes web forwards self-healing while respecting the user's explicit on/off choice:

- Each profile remembers whether the user last turned web forwards on or off, using the same per-profile desired-state pattern remote editor access already uses.
- On an explicit app launch, profiles whose desired web-forwards state is on restore automatically once valid credentials are available; profiles left off never turn on by themselves.
- Transient failures on both initial startup and mid-session drops retry with exponential backoff capped at a configurable ceiling (proposed 2 minutes) instead of stopping after 1 failed start or 3 drops.
- Configuration errors, refused permissions and terminated instances remain terminal and stop immediately in `Error`.
- Expired sign-in enters a waiting-for-sign-in state rather than permanent `Error` and resumes automatically after the next successful authentication.
- The state machine and helper status expose the retry state and last error so the menu clearly distinguishes retrying from broken.

No new external services or dependencies are added. Spec review has not run yet; all checks in the Test Plan are planned unit and workflow tests using fake timers and fake auth/tunnel providers. Acceptance authorizes task breakdown and implementation on a feature branch; shipping and merging remain separate approvals.

### Background

**Harm statement.** Users relying on routed web forwards lose browser access whenever a transient SSM channel break exhausts the 3-attempt budget, whenever an initial start hits a brief network blip, or after every app restart or reboot. The simplest alternative without code changes is asking users to manually restart web forwards from the tray menu; that loses to automatic restore and bounded-backoff retries because transient channel breaks occur repeatedly overnight and manual restarts interrupt browsing without adding safety.

Current state observed in source:

- `HelperRuntime` starts web forwards only on the explicit `startWebForwards` command (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:228-230`). The `appLaunch` handler restores editor access (`self.editor.onLaunch(explicit:)`) and does not touch web forwards (`HelperRuntime.swift:219-222`).
- `WebForwardsStateMachine` defaults `maxReconnectAttempts` to `3` and `reconnectBackoff` to `.seconds(5)` (`SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift:44`).
- In `WebForwardsStateMachine.run`, `reconnecting` starts `false` (`WebForwardsStateMachine.swift:173`). When an initial attempt throws, `!reconnecting` is true on line 234 (`WebForwardsStateMachine.swift:234`), so the state machine immediately transitions to `.error` and returns without retrying.
- After a drop, `attempt >= maxReconnectAttempts` (`WebForwardsStateMachine.swift:234`) or an expired `recoveryBudget` ends the loop in `.error` permanently.
- Sign-in expiry is classified as `terminal` (`WebForwardsStateMachine.swift:229-233`), stopping the loop until the user manually clicks Start Web Forwards again after signing in.

## Scope

In:

- Persisting per-profile desired web-forwards state (`desiredOn: Bool`, default `false`) in local app state alongside existing per-profile remembered state.
- Restoring web forwards in `appLaunch` (explicit launch) and macOS `AppLaunchHandler` when `profile.webForwards?.enabled == true` and `desiredOn == true`.
- Retrying transient failures on both initial connect and post-drop reconnect using exponential backoff (for example 5s, 10s, 20s, 40s, 80s, capped at 120s) while `desiredOn == true` and `settings.autoReconnect == true`.
- Preserving immediate terminal `.error` transitions for invalid configuration, terminated instances, missing dependencies (`InstallationChange`, `CapabilityError`), rejected authorization and permission denials.
- Handling sign-in expiry by transitioning to a waiting-for-sign-in state and automatically resuming when `AuthorizationSession` completes sign-in.
- Exposing retry attempt count, next retry or retry message, and last error message in `WebForwardsStateMachine` and helper status payloads.

Out:

- Turning web forwards on automatically for profiles where the user never turned them on or explicitly clicked Stop.
- Starting a stopped EC2 workstation during background launch restore or reconnect (keep the existing rule in `WebForwardsStateMachine.swift:272-273` that recovery never starts a stopped instance).
- Changing editor Remote-SSH expiry behavior (tracked separately in [vhco-pro/ssm-connect#47](https://github.com/vhco-pro/ssm-connect/issues/47)).
- Isolating busy local forward ports (covered separately by [vhco-pro/ssm-connect#60](https://github.com/vhco-pro/ssm-connect/issues/60)).

## Design

### Desired-state persistence and launch restore

- Store a per-profile boolean (keyed by `profile.id`) in the existing local state store used by `RemoteDevelopmentStateMachine` for remembered editor state. Missing keys default to `false`, so upgrading from an earlier release never turns web forwards on unexpectedly.
- `connect()` sets `desiredOn = true` and persists it; `stop()` sets `desiredOn = false`, cancels any retry/wait task, and persists it.
- Add `onLaunch(explicit: Bool)` to `WebForwardsStateMachine`, registered with `AppLaunchHandler` and called from `HelperRuntime`'s `appLaunch` command (`HelperRuntime.swift:219-222`) alongside `editor.onLaunch`. When `explicit` is true, `profile.webForwards?.enabled == true`, and `desiredOn == true`, `onLaunch` calls `begin(recovering: true)` so launch restore uses `refreshIfNeeded` and never starts a stopped workstation.

### Retry loop and backoff

In `WebForwardsStateMachine.run` (`WebForwardsStateMachine.swift:172-245`):

- Replace the fixed 3-attempt stop on transient errors with capped exponential backoff (`min(base * 2^(attempt-1), maxBackoff)` where default `base = 5s` and `maxBackoff = 120s`) whenever `settings.autoReconnect` is true and the error is non-terminal.
- Apply the same transient retry behavior on the first attempt as on post-drop recovery, resetting `attempt = 0` once the tunnel reaches `.on`.
- Keep `lastErrorMessage` and `retryMessage` (for example `Retrying in 20s after: <reason>`) populated while in `.starting` so the menu shows both that retries are active and what failed last.
- Keep terminal errors (`WebForwardsError.invalidConfiguration`, `EC2Error.instanceTerminated`, `InstallationChange`, `CapabilityError`, rejected authorization, permission denied) transitioning straight to `.error` without retrying.

### Sign-in expiry and resume

- When authentication fails with sign-in required (`AuthError` sign-in required or `(auth as? AuthorizationSession)?.status == .signInRequired`), transition to a distinct waiting state (or `.starting` with `waitingForSignIn = true` and a clear status message) instead of exiting permanently.
- Subscribe to successful sign-in notifications on `AuthorizationSession` (or helper sign-in completion); when sign-in succeeds while `desiredOn == true` and web forwards are waiting for sign-in, immediately trigger a fresh connect attempt with `attempt = 0`.

### Concurrency, partial failure and rollback

- **User stops during backoff or sign-in wait.** `stop()` cancels `task`, sets `desiredOn = false`, clears `retryMessage` and `lastErrorMessage`, and transitions immediately to `.off`.
- **Profile switch or config edit during retry.** `apply(profile:settings:)` updates the active profile and cancels any in-flight retry for the previous profile; if the newly selected profile has `desiredOn == true` and is not running, it restores cleanly without leaking the previous profile's tunnel.
- **Upgrade and rollback.** New desired-state key defaults to `false` on upgrade; rolling back ignores the stored key safely without corrupting existing settings.

## Acceptance Criteria

- [ ] AC-01: Turning web forwards on persists the profile's desired state; calling `onLaunch(explicit: true)` on a fresh state machine restores web forwards automatically without starting a stopped workstation.
- [ ] AC-02: Turning web forwards off persists `desiredOn = false`; calling `onLaunch(explicit: true)` leaves web forwards `.off`.
- [ ] AC-03: A transient failure on the first connect attempt retries with exponential backoff capped at the configured ceiling instead of stopping in `.error`, and reaches `.on` once the transient failure clears.
- [ ] AC-04: Repeated transient drops past 3 consecutive failures continue retrying with capped backoff while `autoReconnect` is enabled, and reset the backoff delay after a successful connection.
- [ ] AC-05: Terminal failures (invalid configuration, permission denied, missing dependency, terminated workstation) still stop immediately in `.error` with no retry.
- [ ] AC-06: When sign-in expires, web forwards record that they are waiting for sign-in and resume automatically after the next successful sign-in while `desiredOn == true`.
- [ ] AC-07: While retrying, `WebForwardsStateMachine` and helper status payloads expose both the retry status and the last error message, and calling `stop()` cancels the retry immediately.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | Workflow and helper tests verifying `connect()` persists desired state, a new `WebForwardsStateMachine` / `HelperRuntime` receiving `appLaunch(explicit: true)` enters `.on` when the workstation is running, and never calls `ec2.startInstance` when the workstation is stopped. |
| AC-02 | Workflow test verifying `stop()` clears desired state and subsequent `onLaunch(explicit: true)` stays `.off` with zero auth or tunnel calls. |
| AC-03 | Workflow test with a fake `sleep` recorder where attempt 1 fails with a transient tunnel error and attempt 2 succeeds, verifying `.on` is reached and the recorded backoff delay matches the initial interval. |
| AC-04 | Workflow test simulating 6 consecutive transient failures followed by success, verifying recorded delays grow exponentially up to the cap and reset to the base interval after a later drop. |
| AC-05 | Table-driven workflow test covering invalid config, permission denied, `CapabilityError` and `EC2Error.instanceTerminated`, verifying immediate `.error` and zero `sleep` calls. |
| AC-06 | Workflow test where `auth` reports sign-in required and later emits a successful sign-in event, verifying web forwards wait cleanly and transition to `.on` without a manual `connect()` call. |
| AC-07 | Workflow and helper tests verifying `retryMessage` and `lastErrorMessage` are populated during backoff and cleared when `stop()` cancels the retry task. |

## Tasks

None yet; written once the document is planned.

## Open Questions

### Q1: Should launch restore wait indefinitely for a stopped workstation, or pause until the user starts it?

**Recommendation:** A. Keep the existing 30-minute readiness wait (or fail cleanly without starting the workstation) so launch restore never silently incurs EC2 start charges.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Never start a stopped workstation on launch restore** | Matches editor launch restore and avoids unexpected AWS compute starts after a reboot. | If the workstation is stopped when the user boots their PC, they still click Start once. |
| **B. Auto-start the workstation on launch restore** | Zero clicks even when the workstation was stopped overnight. | Opening the laptop starts a billable EC2 instance automatically. |

**Why this is yours:** Whether app launch may start a stopped EC2 instance is a cost and surprise-behavior decision.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |

## Sources

- [vhco-pro/ssm-connect#59](https://github.com/vhco-pro/ssm-connect/issues/59): Problem statement, Windows channel-break observations and proposed recovery behavior.
