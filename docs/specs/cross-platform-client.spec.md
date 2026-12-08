---
status: complete
status_description: "The 2026-11-25 completion record covers the original branch. The owner accepted the reconciliation on 2026-12-05. The Windows preview includes browser, reconnect notification and attached-file fixes. Native follow-up is tracked in #40."
issue: null
goal: "Use SSM Connect on macOS, Windows and Linux through one shared Swift implementation of its connection behavior, retaining native interfaces and current macOS functionality."
branch: feat/shared-swift-core
covers:
  - SSMConnectKit/
  - SSMConnect/
  - windows/
  - linux/
  - contracts/
  - packaging/
  - project.yml
  - README.md
  - gitversion.yml
  - spikes/
  - scripts/
  - .github/workflows/
  - docs/specs/macos-trusted-distribution.spec.md
  - docs/specs/ssm-connect.spec.md
---

# Shared Swift core and native desktop clients

## Context

### Owner summary

SSM Connect already supplies the required workstation workflows on macOS. The
owner wants the same application on Windows and Linux while reusing that working
Swift implementation. The selected direction is one shared Swift core with
native presentation and platform adapters. It does not require a Go, Rust or C#
rewrite of the connection algorithms.

This revises the August design, which deliberately maintained separate Swift and
C# cores with shared behavioral tests. Windows C#/WPF work remains useful for its
UI, operating-system adapters, installer experience and tests. Its duplicate
domain, authentication and workflow implementations are reference material, not
the new runtime architecture. The earlier Swift target separation is also useful,
but it predates the current macOS browser, editor, profile and recovery features.
Implementation must preserve the current versions of those features.

The consolidation branch starts from released macOS main at
`eb4f0bc0b8f98f206ed519feb461c70ba3614b41`. A preservation merge retains the
old branch and all 42 formerly dirty/untracked source files without applying
them over current macOS code. The preserved implementation is accessible through
Git history, not included as a second active core. Extraction pointers appear
below.

The owner has decided the open design choices. Each Windows and Linux shell
runs its own private Swift helper as a child process over pipes, ending with the
shell; macOS keeps linking the core in-process. Nothing is replayed: if the
helper stops, its processes and editor channels end with it and in-flight
actions fail. The app starts at most one automatic replacement, and none when
the first helper fails at startup; otherwise it shows an error with Retry.
Installing over or removing a running app asks first on Windows. On Linux the
running app keeps its established connections and never starts a file from a
different build, apart from a plugin swapped in the instant between its check
and its start: an action, including a new editor channel from an open VS Code
window, whose files were replaced or removed is refused with a request to
restart or quit. A failed Linux install is repaired by
installing again. macOS keeps support for installed Chrome and Zen versions.
Windows supports installed Chromium-based browsers (Chrome in any channel, Chromium, Edge, Brave,
Vivaldi) in Separate Browser mode, including after an automatic update.
Linux supports the Chrome version tested on that platform. Both defer Zen, Apply Browser Setup and
Restore Browser Settings to [#38](https://github.com/vhco-pro/ssm-connect/issues/38).
The DCV desktop becomes optional: the editor,
web forwards and tunnels are the primary paths and work against targets with no
desktop and on clients without Viewer. The first release targets macOS
14+ on Apple silicon, Windows 11 24H2 (build 26100) or later on x64, Fedora 43 x86-64 with KDE Plasma 6 and
Ubuntu 24.04 LTS x86-64. Linux gets a Qt 6 shell; Windows keeps WPF. Windows ships
a per-user, unsigned WiX MSI through WinGet; Linux ships `.rpm` and `.deb` files
on the GitHub Release. Code signing (SignPath Foundation) and apt/dnf
repositories on pkg.vhco.pro are later features. Performance budgets against the
current macOS release are a follow-up feature, not part of this one (owner decision,
2026-11-23, [#37](https://github.com/vhco-pro/ssm-connect/issues/37)); the
measurement harness stays in `scripts/perf`.

AWS's Swift SDK and its C runtime do not support Windows, and AWS treats
Windows as a backlog feature request. The core therefore reaches AWS through
its own small client on every platform, for the 12 AWS requests it makes: 11
through the SDK today and its direct STS identity request. The app already runs
SSO and its credential cache itself and passes the SDK fixed credentials, so the
SDK only signs, sends and parses those calls. The client retries with one fixed
policy equal to the SDK's defaults and always uses the regional endpoint; AWS
retry settings and configured endpoints no longer affect SSM Connect, and the
STS identity request reaches the correct host in China regions. With the shared
preflight that refuses an action missing a hard requirement before any AWS call,
these are the four named exceptions to preserving macOS behavior. The client is
proven on Linux and Windows first; macOS switches to it last, once its full
suite and native flows pass, and the SDK and its C runtime then leave every
build. The client also corrects a skewed local clock the way the SDK does,
learning a per-host offset from the server's `Date` header, for every request
the SDK sends today. This revision adds that after the T5 live run showed a
machine with a 9-hour clock error failing. The direct STS identity request keeps
today's behavior and still fails under such an error, as it does in today's app.

Progress is recorded in Tasks. The AWS client, the helper, both shells, the
adapters, the extraction and the packages are built (T4 to T26, T32 to T49), and
native acceptance has run on Windows 11, Fedora 43 and Ubuntu 24.04 (T28, T29)
and on macOS (T27), finding and fixing defects along the way. Apart from AC-31, no acceptance criterion is
ticked: by owner decision of 2026-11-24, reconfirmed on 2026-11-25 after the release
revision, each carries its evidence and a residual on #40 for the native checks that
did not run or that the review could not observe.
Revision of 2026-11-24 after the owner asked why the shared tag action was dropped:
the release had replaced it with a direct GitVersion call and kept a
repository-specific configuration, against the delivery standard. Versioning now
goes through `vhco-pro/version-workflow` with the bundled configuration, after the
checks, in one workflow that also publishes (AC-31, T83 to T95). For releases this
means: `chore` commits, dependency updates among them, now bump the patch and cut a
release; the `release:preview` label on a PR replaces the `test_tag` dispatch; the
checks run on every branch push, and the feasibility spikes are deleted; a failed release is retried with Re-run failed
jobs while no newer run of its branch is queued or running; and a tag pushed by hand publishes nothing. The WPF and Qt shell tests
still run after the tag, so one that always fails leaves that release without its
asset; the full macOS package suite runs before the tag, so a failing macOS test
blocks it. Building and testing every artifact once before the tag is #43. The
release ran on PR #41: branch prereleases now get an RPM-legal version (T88); a
second run at a tagged head had tagged the same commit again, fixed at its source
in gitversion-tag-action v7.0.5 and version-workflow v0.1.3 (T89); and two macOS
tests that failed only on hosted runners wait for the work itself (T87, T90).
AC-31 is met. The owner reconfirmed the residuals on #40, and the other criteria
carry their evidence and residuals again (T86).

This revision adds two owner decisions from that native acceptance
(2026-11-22). First, the Windows and Linux shells offer every user action and
setting the macOS menu, settings window and profile editor offer, not the
smaller set they had then. Each runs the shared workflow through a helper
command and keeps macOS's confirmations and availability rules. Controls that
interrupt work in progress, such as Cancel Recovery and Stop Remote Access,
cancel the running command, as Disconnect does (owner decision). A committed
inventory lists every macOS control with its helper command and its Windows and
Linux control, and tests on each platform fail when one is missing. Second, on
Windows and Linux the DCV connection file stays on disk for 120 seconds after
the Viewer is asked to open it, instead of 5: a cold Viewer start on Ubuntu took
about 70 seconds and found the file already gone. Connect does not wait for that
window, and the file is removed at Quit, and after a crash by a later connect's
sweep once its window has passed, both new in the helper. macOS keeps its 5 seconds unchanged, so its connect
timing and the four named exceptions to preserving macOS behavior stay as they
are (owner decision). The missing-Viewer message also stops naming the macOS
install path on Windows and Linux.

This draft replaces the old two-core scope; its historical acceptance and
passing tests do not carry over. Each task runs under the authority the owner
gives for it; the live AWS runs of T5 used the owner's own profile with their
approval. Installing or replacing the app, running workstation operations
beyond T5's read-only checks and port forward, and releasing still need separate
approval.

Revision of 2026-11-23 (owner decisions): performance budgets leave this feature for
[#37](https://github.com/vhco-pro/ssm-connect/issues/37); GetSecretValue, which no
remaining single-user workstation can exercise natively, rests on its recorded
fixtures and client tests; sleep is tried on the Windows and Linux sandbox VMs and
otherwise rests on the tests; and the Windows installer must survive a cancelled or
failed upgrade before shipping. T28 had reported that one left the next upgrade
installing beside the old version. Run over SSH, a failure injected after the prior
version's removal did not reproduce it; run from the signed-in session, as users
install, the rollback cannot rewrite the prior version's registration and leaves its
files unregistered (T63). The same limit means a failure after the new version has
registered itself would leave that registration behind. Revision of 2026-11-24: the
MSI now removes the prior version after InstallFinalize, once it has installed and
registered itself, and the AC-21 check fails an upgrade just before it registers
itself, where a rollback has nothing to rewrite (T77). Two failures remain: a
failure in Windows Installer's publishing steps after the new version registers
itself, where the check confirms the package runs nothing, leaves a stale entry that blocks the next install, and a failure while removing
the prior version leaves the new version working but the prior one unregistered
with its files left behind. They are a known limit with no recovery claimed, and
the install guide asks users to report a refused upgrade (owner decisions after
R-36 and R-37, T78, T80). On Linux, finding a browser may run its `--version`
before an unsupported version is refused, the one process AC-25 allows first
(owner decision, T79). For the same reason as GetSecretValue, single-user
desktop connections rest on the connection state machine tests and fixtures,
while multi-user desktops stay natively proven (owner decision after review
R-32). After review R-31, Use My Browser (Zen) on Windows and
Linux also moves to a follow-up
([#38](https://github.com/vhco-pro/ssm-connect/issues/38)), with Chrome's Separate
Browser mode supported there now; and AC-29's native pass leaves the controls it
cannot reach (replacement and recovery, Copy Password, Linux keyboard input,
Ubuntu's portal file picker) to the parity and helper tests, while Retry
Authorization and Set Up a Workstation are still exercised natively (T66). Review
R-33 found that the Windows and Linux shells never report waking from sleep, so their
connections never get macOS's reconnect-on-wake check: each shell now sends the
helper a `systemWake` command on resume (T70 to T75), and helper tests cover the web
forwards and editor recovery that follow a sleep (T76). Windows support starts at
Windows 11 24H2, as the installer already requires (owner decision, 2026-11-24).
During the macOS native acceptance (T27), two owner decisions of 2026-11-24: a
force-quit macOS app leaves its plugin and ssh running, as the current release
does (both observed under `kill -9`), and ending them moves to
[#39](https://github.com/vhco-pro/ssm-connect/issues/39); and AC-26's upgrade and
rollback runs in the owner's account with full backups and a scratch Zen profile
instead of a separate macOS user, which needs an administrator password and a GUI
login: the copied-back files must be byte-identical, and the preferences domain
must match the backup's `defaults export` decoded, before and after a normal
relaunch. A normal Quit and Disconnect on macOS stay inside AC-18's native proof
(owner decision after review R-39), and macOS cancellation, logout and sleep rest
on new failing-first tests, including a check that a wake reconnect ends the old
plugin (T81), and on the existing editor stop, restore and cancel tests (owner
decisions after reviews R-40 and R-41).

### Harm and the simplest alternative

The harm is observed, constant and does not resolve without work: SSM Connect
runs only on macOS, so the owner and colleagues on Windows 11 and Linux reach
the workstation through hand-assembled AWS CLI, Session Manager plugin, SSH and
DCV steps, or not at all. Every connection then repeats manual SSO sign-in,
instance lookup, port forwarding and editor and browser setup that the macOS app
does in one action, and each step can be skipped or done insecurely (for
example a long-lived SSH key, or a browser whose proxy setting routes all
traffic). The simplest alternative without new machinery is to document those
CLI steps per platform, or to keep the earlier separate C# core. Documentation
leaves every user to repeat and secure the steps by hand. A second core
duplicates every authorization, recovery and consent rule and has already
diverged from the macOS features added since August. One shared Swift core
behind native shells gives Windows and Linux the same behavior with one
implementation to keep correct, which is why this design is preferred.

### Existing workflow and baseline

The repository previously used separate specifications, plans and reviewer
summaries. The historical
[region-failure plan](https://github.com/vhco-pro/ssm-connect/blob/eb4f0bc0b8f98f206ed519feb461c70ba3614b41/docs/plans/bug-invalid-region-connect-failure.plan.md)
and
[implementation summary](https://github.com/vhco-pro/ssm-connect/blob/eb4f0bc0b8f98f206ed519feb461c70ba3614b41/summaries/bug-invalid-region-connect-failure.md)
record that process. Those files have been removed from the active tree, not
from Git history. No pinned repository instruction entry point existed at the
inspected main commit.

[AGENTS.md](../../AGENTS.md) now pins vh-adlc conventions and declares
`docs/specs/` as the feature root. This document contains the active spec and
plan; historical plans and summaries are not an alternative execution route.

All remaining macOS worktrees were clean in the 2026-11-12 inventory. Their
delivery heads match merged pull requests and are included in released main:
[profile/auth work](https://github.com/vhco-pro/ssm-connect/pull/26),
[distribution specifications](https://github.com/vhco-pro/ssm-connect/pull/27),
[editor continuation](https://github.com/vhco-pro/ssm-connect/pull/28),
[replacement/browser work](https://github.com/vhco-pro/ssm-connect/pull/31) and
[recovery guidance](https://github.com/vhco-pro/ssm-connect/pull/34).
Distribution signing remains specified, not implemented.

Current macOS behavior is defined by the
[client spec](ssm-connect.spec.md),
[portable profiles](portable-profiles.spec.md),
[web forwards](web-forwards.spec.md),
[browser bootstrap](browser-bootstrap.spec.md),
[native editor](remote-vscode.spec.md) and
[workstation replacement](logical-workstation-replacement.spec.md).
Preserve their documented limits as well as their implemented behavior.
[Integrated editor-browser routing](remote-browser-private-dns.spec.md) and
[trusted macOS distribution](macos-trusted-distribution.spec.md) retain their
separate, unfinished scopes.

At the pre-extraction baseline (`eb4f0bc`), the
[package manifest](../../SSMConnectKit/Package.swift) built one umbrella target,
and OS responsibilities were mixed into orchestration (both files have since
moved into the extracted targets that T7 to T13 record):
`SSMConnectKit/Sources/SSMConnectKit/StateMachine/ConnectionStateMachine.swift:1`
imported Darwin and owned shutdown signals;
`SSMConnectKit/Sources/SSMConnectKit/Auth/AWSAuthProvider.swift:1` imported AppKit
and opened the browser. These were boundaries to refactor, not a reason to translate
the working algorithms into another language.

### Observed credential-free portability results

[Run 43134523059](https://github.com/vhco-pro/ssm-connect/actions/runs/43134523059)
tested commit `6c78b919ad64c36a0b5dcdc0cea78e698079dbff` with Swift 6.4.2.
The isolated package retained AWS SDK for Swift 1.7.62, aws-crt-swift 0.64.1
and Yams 6.2.2 from the application lockfile.

| Native test environment | Unchanged region/config code and helper protocol | Locked SDK/YAML build and load |
| --- | --- | --- |
| Ubuntu 24.04 x86-64 | Passed all eight command/error/shutdown responses. | Passed; six SDK client types linked and YAML decoded to the expected version. |
| Windows Server 2025 x86-64, build 26100 | Passed the same eight responses. | Failed while importing the AWS CRT C modules. YAML was not independently verified on Windows. |

The Windows failure reaches `aws-c-common/include/aws/testing/aws_test_harness.h`
through the generated `AwsCCommon` module includes. Diagnostics include
undeclared `EXCEPTION_EXECUTE_HANDLER`, `GetConsoleMode` and `SetConsoleMode`,
followed by inability to build `AwsCAuth`. This is a dependency/build
compatibility observation, not evidence that Swift or the reused model/parser
code cannot execute on Windows.

The first run used Swift 6.4.2's default `swiftbuild` backend.
[Follow-up run 43136183821](https://github.com/vhco-pro/ssm-connect/actions/runs/43136183821)
tested commit `588666555e691b6e5432879e535d20fe61ef2334` without changing pinned
dependencies:

- Linux repeated both passing checks.
- Windows repeated the passing model/helper checks with both backends.
- Windows `swiftbuild` reproduced the AWS CRT module-header errors.
- Windows `native` instead failed compiling
  `aws-c-io/source/bsd/kqueue_event_loop.c` because `sys/event.h` is absent.
  The pinned CRT manifest has Windows-specific exclusions but does not exclude
  `source/bsd` in that branch. The native backend is also deprecated.

Changing the backend alone therefore does not unblock the locked Windows
dependency build, and no newer release does either. aws-crt-swift v0.64.3, the
latest, still compiles `aws-c-io/source/bsd` on Windows; AWS states on
[aws-crt-swift#289](https://github.com/awslabs/aws-crt-swift/issues/289) that
neither aws-crt-swift nor aws-sdk-swift supports Windows; and the one community
attempt, [aws-crt-swift#290](https://github.com/awslabs/aws-crt-swift/pull/290),
closed in 2024. The SDK signs and sends through those C libraries, so upstream
Windows support means porting several of them. The app uses 11 SDK operations
and passes the SDK static credentials it obtained itself
(`SSMConnectKit/Sources/SSMConnectKit/Services/SSMClients.swift:20-30`), and it
already signs its STS identity request without the SDK (`STSPresigner`).

These are subset and dependency-loading checks. No full connection state
machine, real SSO/refresh, SSM session, native GUI or desktop integration has
been verified. No product acceptance criterion is marked met by this spike.

## Scope

Included:

- Extract and reuse current Swift domain, configuration, authentication and
  desktop/web/editor workflow behavior.
- Keep the macOS SwiftUI interface and its observable user behavior.
- Supply Windows and Linux interfaces backed by that same Swift core, offering
  every user action and setting of the macOS menu, settings window and profile
  editor (owner decision, 2026-11-22). The Zen-only controls (Use My Browser,
  Apply Browser Setup, Restore Browser Settings) stay visible under macOS's rules
  and refuse naming the browser capability until
  [#38](https://github.com/vhco-pro/ssm-connect/issues/38) (owner decision,
  2026-11-23).
- Implement OS adapters for process ownership, files, local integration,
  notifications and other native capabilities.
- Reuse historical Swift separation, Windows UI/adapters, fixtures and packaging
  work selectively, with current regression tests.
- Preserve profile compatibility, consent, target identity, recovery and
  independently releasable platform artifacts, including macOS upgrade from and
  rollback to the current release.
- Support this first-release matrix: macOS 14 or later on Apple silicon (the
  current release baseline), Windows 11 24H2 (build 26100) or later on x64, as the
  installer and WinGet manifest require (owner decision, 2026-11-24), Fedora 43
  x86-64 with KDE Plasma 6,
  and Ubuntu 24.04 LTS x86-64 with its default desktop.
- Ship a per-user WiX MSI for Windows, attached to the GitHub Release and
  published through WinGet as `VHCo.SSMConnect`, and `.rpm` (Fedora) and `.deb`
  (Ubuntu) packages attached to the GitHub Release.

Not included:

- A second implementation of connection algorithms in C#, Go or Rust.
- Transpiling SwiftUI, replacing native desktop rendering with a web UI, or
  introducing a permanent system service without a separate decision.
- Replacing Session Manager plugin, OpenSSH, Amazon DCV or their wire protocols.
- Changes to remote workstation infrastructure, SSH policy, browser policy or
  the companion session agent merely to make a client test pass.
- Any OS, distribution, desktop or CPU outside the matrix above, including
  Windows on ARM64. A target is added later only with dependency and native proof.
- Code signing for Windows or Linux artifacts. Windows signing through SignPath
  Foundation is a later feature; the MSI ships unsigned.
- Hosted apt or dnf repositories. Signed repositories on pkg.vhco.pro are a later
  feature.
- AWS operations beyond those the app uses today, a fork of aws-sdk-swift or
  aws-crt-swift, or contributing Windows support to them.
- Automatically including unfinished features from related specifications.
- Performance budgets and their measurement (startup, idle resources, UI
  response and connection time against the current macOS release). A follow-up
  feature ([#37](https://github.com/vhco-pro/ssm-connect/issues/37)) measures them
  with the harness in `scripts/perf` (owner decision, 2026-11-23).
- Ending the macOS app's plugin and ssh processes, and removing their temporary
  SSH key folder, when the app itself is force-quit or crashes. The macOS app runs the core in-process, as today, and
  like the current release it leaves those children running after a `kill -9`
  (both builds observed in T27; the children are signalled only from the quit
  handler, `ConnectionStateMachine.swift:141-154` at eb4f0bc);
  a normal Quit ends them. A follow-up
  ([#39](https://github.com/vhco-pro/ssm-connect/issues/39)) adds that cleanup
  (owner decision after the macOS acceptance, 2026-11-24).

## Design

### One implementation, several shells

```text
macOS SwiftUI --------+
Windows native UI ---+--- versioned commands/events --- shared Swift core
Linux desktop UI ----+                                      |
                                                      platform ports
                                                           |
                                                OS-specific adapters
```

The same core source supplies profile rules, authorization coordination,
connection state machines, retry/cancellation policies, transport orchestration
and recovery decisions on every supported platform. Each target is compiled and
packaged for its OS/architecture. Native adapters remain necessary beyond the UI.

The presentation layer renders snapshots and sends commands. It must not
reimplement AWS sequencing, retry rules, profile validation or target/lease
ownership. The Windows shell stays C#/WPF and the Linux shell is Qt 6, with its
tray icon through StatusNotifierItem. Neither justifies retaining the separate
C# core.

Use the historical target split as prior art:

| Boundary | Responsibility |
| --- | --- |
| `SSMConnectDomain` | Models, validation, portable document semantics, state/event values and typed errors. |
| `SSMConnectWorkflow` | Authentication and desktop/web/editor orchestration against injected ports. |
| `SSMConnectAWS` | The SSM Connect AWS client below: signing, the operations the app uses, retries and error translation. |
| Platform adapters | Native files, process containment, browser/editor integration, clipboard, notifications and startup. |
| UI/composition | Native presentation, user consent, event observation and dependency assembly. |

Names may be adjusted when tasks are written. Preserve compatibility through
the existing umbrella where needed; do not make current macOS callers migrate
unnecessarily. Domain/workflow boundaries must not import AppKit, SwiftUI,
Darwin, ServiceManagement, UserNotifications or expose AWS client or native UI types.
Foundation APIs also require platform checks; importing Foundation is not proof
that every API used is portable.

### Integration and feasibility

Windows and Linux shells drive the core through a private Swift helper. Each
shell starts its own helper, bundled beside it in the same package, as a child
process connected by anonymous stdin/stdout pipes; there is no named pipe,
socket or other endpoint. Each helper runs in its own container: on Windows a
job object created for that helper with kill-on-close, whose only handle the
shell holds; on Linux a transient systemd user service whose main process is the
helper, created with `BindsTo=` and `After=` on the shell's own systemd scope.
The Linux shell creates its own scope at start-up, including when a desktop or
terminal places it in an existing scope. It starts the helper only after the user
manager has moved the shell into the new scope. The helper also exits when its stdin pipe closes.
When the shell ends, the job handle closes on Windows, and on Linux the shell's
scope stops, so systemd stops the helper's unit. Either way the operating
system ends every process in the container, including plugin and SSH
descendants, even when the helper is hung. When a helper stops
while the shell keeps running, the shell explicitly ends that helper's container
(`TerminateJobObject` on Windows, stopping the unit on Linux) and waits until it
reports no remaining processes before it starts any replacement. Linux requires a
successful systemd query showing that the unit is gone or inactive and dead. While
its state is unknown, the shell keeps waiting and blocks automatic and manual restart.

Only access channels live in that container: the Session Manager plugin, SSH
tunnels and other processes that carry a connection. Applications that hold the
user's work, VS Code, DCV Viewer and browsers, are never started inside it,
because Windows job membership and a systemd unit are inherited by every child,
including the app the `code` CLI hands off to
(`SSMConnectKit/Sources/SSMConnectKit/StateMachine/RemoteDevelopmentStateMachine.swift:637-643`).
The helper asks its shell to start them instead: on Windows the shell starts them
from its own process, which is outside every job; on Linux it starts each in its
own transient systemd user scope. They therefore survive a helper or shell
failure, as they survive an app crash on macOS today, while the channels they use
end with the helper. The shell is single-instance
per user session: a second launch focuses the running one. The macOS app links
the core in-process, as today. Nothing else needs the helper: the SSH proxy is a
separate executable that reads a lease file (`SSMConnectKit/Package.swift:14`,
`SSMConnectKit/Sources/SSMConnectKit/Tunnel/RemoteSSHBridge.swift:115`).

The helper exposes high-level commands, ordered state/events, typed failures,
cancellation and explicit shutdown, and UI updates stay responsive. The protocol
defines framing and a start-up handshake that refuses a helper from a different
build than its shell. Swift object layouts never cross a foreign-language
boundary. Diagnostics go to stderr or a log, never into the protocol stream.

Command delivery follows these rules:

- Each command carries a shell-chosen ID. The core alone owns state: before any
  side effect it admits the command or refuses it with a typed error against its
  current state, and answers each admitted command with exactly one terminal
  result: completed, failed with a typed error or cancelled. Generations stay
  internal to the core, per workflow, as `AuthorizationSession` keeps them today
  (`SSMConnectKit/Sources/SSMConnectKit/Auth/AuthorizationSession.swift:197-226`),
  so cancelling one workflow cooperatively never affects another. A cancel that
  times out (below) replaces the helper and so ends every workflow it owns.
- Pipes do not drop individual replies; a reply is lost only when the helper
  exits. The shell then fails every in-flight command with a "core stopped"
  result, ends the old helper's container as above, and then starts one
  replacement helper. Neither side ever resends a command; the user starts the
  action again if they want it.
- Every helper, including the first, must complete its handshake within 10
  seconds and answer a heartbeat every 15 seconds. A helper that misses either is
  killed and counts as stopped. The shell starts at most one automatic
  replacement; that allowance comes back after a helper has run healthy for 10
  minutes or when the user presses Retry. When no automatic replacement is
  available, including when the first helper fails, the shell starts no helper
  and shows "SSM Connect core unavailable" with a Retry action. Retry starts one
  new helper under the same rules.
- Any pending command can be cancelled from the UI. If the core does not confirm
  the cancel with a terminal result within 10 seconds, the helper counts as
  unresponsive and is handled as stopped. No command has a new overall deadline;
  an AWS call waits as it does on macOS today until it finishes or is cancelled.
- The helper owns its editor leases, as the macOS app process owns them today
  (`SSMConnectKit/Sources/SSMConnectKit/StateMachine/RemoteDevelopmentStateMachine.swift:62-65`).
  When a helper stops, its leases' owner is gone, so the SSH proxy ends those
  channels (`SSMConnectKit/Sources/SSMConnectKit/Tunnel/RemoteSSHBridge.swift:40-63`)
  just as a macOS app crash ends them. VS Code keeps unsaved windows, and the
  existing editor recovery flow reconnects them through the replacement helper.
  The proxy and the plugin it starts run under VS Code's SSH, outside the
  helper's container, as on macOS today; they end when the lease owner is gone
  or VS Code closes the SSH connection. A proxy that is itself suspended is
  outside this cleanup guarantee, as on macOS today.
- An AWS call whose response never arrives is handled inside the core exactly as
  the in-process macOS app handles it today. The client
  has no server-side session cleanup today
  (`SSMConnectKit/Sources/SSMConnectKit/Services/SSMClients.swift:7-10`) and gains
  none: an SSM session AWS started before a helper stop, whose ID the client never
  received, ends at the account's Session Manager idle timeout.

### AWS client

The core reaches AWS through one SSM Connect AWS client on every platform,
written in Swift on Foundation's `URLSession` (FoundationNetworking on Linux and
Windows) and an XML parser for EC2 and STS responses. It implements exactly the
AWS requests the app makes today, including the STS identity request that
currently bypasses the SDK
(`SSMConnectKit/Sources/SSMConnectKit/Auth/STSIdentityResolver.swift:16-25`):

| Service | Operations | Protocol |
| --- | --- | --- |
| SSO OIDC | RegisterClient, StartDeviceAuthorization, CreateToken | REST JSON, unsigned |
| SSO | GetRoleCredentials | REST JSON, SSO bearer token |
| EC2 | DescribeInstances, StartInstances, StopInstances | EC2 Query, Signature Version 4 |
| Systems Manager | DescribeInstanceInformation, StartSession | AWS JSON 1.1, Signature Version 4 |
| Secrets Manager | GetSecretValue | AWS JSON 1.1, Signature Version 4 (recorded fixtures and client tests only; no single-user workstation resolves for a native run, owner decision 2026-11-23) |
| EC2 Instance Connect | SendSSHPublicKey | AWS JSON 1.1, Signature Version 4 |
| STS | GetCallerIdentity, sent directly and as the presigned token the agent receives | AWS Query, Signature Version 4 |

It reproduces what the current SDK configuration does for these calls: the
production endpoint the SDK's resolver selects for each region and partition
(standard, China and GovCloud), ignoring configured endpoint settings
(`AWS_ENDPOINT_URL` and its service-specific forms, shared-config endpoints and
the ignore flag); the SDK's retry behavior with nothing configured,
which becomes the client's one fixed policy (attempts, backoff, retryable errors
and retry-after handling), so retry environment variables and shared-config retry
settings no longer affect SSM Connect; and the error results the app's existing
translation receives, so the typed errors and messages users see stay the same.

It also corrects a skewed local clock as the SDK does
(aws-sdk-swift `AWSClockSkewProvider`, smithy-swift `ClockSkewStore`). When a
signed request fails with `RequestTimeTooSkewed`, `RequestExpired` or
`RequestInTheFuture`, or with `AuthFailure`, `SignatureDoesNotMatch` or
`InvalidSignatureException`, the client compares the unadjusted local time taken
when it signed (not the offset signing time) with the response's `Date` header.
The result for that host follows the SDK's transitions: a difference over 300
seconds becomes the stored offset, unless one is stored and the new difference is
within 60 seconds of it, which keeps the stored one; a difference of 300 seconds
or less, or a missing or unparseable `Date` header, clears a stored offset. Any
other error leaves the stored value as it is. The store is process-wide, and each
host's comparison, update and "changed" result happen as one atomic step, so of
several requests that fail with the same skew at once, only the first sees a
change. Requests to a host are signed at the local time plus its stored offset,
and when a skew error changed the stored value (set, replaced or cleared) the
failed request is retried under the fixed policy, counting as an attempt and
waiting its backoff; otherwise the error is handled by the usual retry rules. The T5
live run met this case: a Windows machine with its clock 9 hours fast had every
signed request rejected with `AuthFailure`. The SDK-based app would correct and
retry its SDK requests; its direct STS identity request, sent first in that run,
would still fail, as it does today.

Retries also draw on a retry quota as the SDK's do (smithy-swift
`DefaultRetryStrategy`, `RetryQuota`, `RetryQuotaRepository`). Each client
instance holds one quota per service and region, as each SDK client holds one per
`<ClientName> - <region>`: capacity 500; a retry costs 5, or 10 after a timeout;
a successful call returns the cost of its last retry, or 1 when it made no retry,
capped at 500; a retry, including a clock-skew retry, that the remaining capacity
cannot cover is not made and the error is returned. Code that reuses one client,
as device-code polling does today, therefore shares its quota across calls.

The STS identity request keeps its current single attempt inside the client:
it is never retried and fails on any non-success response, as today's direct
path does (`SSMConnectKit/Sources/SSMConnectKit/Auth/STSIdentityResolver.swift:16-22`).
It takes its endpoint from the client's resolver like every other request, and,
as today, takes no part in clock-skew correction.
Today it hardcodes `sts.<region>.amazonaws.com`
(`SSMConnectKit/Sources/SSMConnectKit/Auth/STSPresigner.swift:16`), so this
changes only China regions, where the correct suffix is `amazonaws.com.cn`.
Ignoring retry settings and configured endpoints, that China correction, and the
capability preflight below are the only intended differences from the current
macOS app, recorded as exceptions in `AGENTS.md`. Signature Version 4 signing is implemented
once and also produces the presigned STS token. Credentials and tokens never
appear in logs or errors. The client adds no operation the app does not use,
and the project does not fork aws-sdk-swift or aws-crt-swift.

Linux and Windows use the client from their first build. The macOS app keeps
aws-sdk-swift until its full package suite and documented native flows pass on
the client; it then switches, and aws-sdk-swift and aws-crt-swift are removed
from the package, so no shipped artifact contains them. Contributing Windows
support to aws-crt-swift is not part of this feature.

### First increment

Before broad extraction, the first accepted implementation increment must prove
the helper and the AWS client on native Windows and Linux. Exercise SSO
authorization/refresh, an AWS service call, real SSM/plugin I/O, cancellation
and owned-child cleanup. A blocker there stops the increment for an owner
decision; it never silently authorizes another core language, a duplicated
workflow or a CLI-based authentication fallback.

The authorized, credential-free spike ran through the former
`swift-portability.yml` workflow and
[its runner](https://github.com/vhco-pro/ssm-connect/blob/b1c433fc6987ba271608af1ca9f6fb5332a5188c/spikes/swift-portability/run.sh).
Both are deleted, with the `spikes/` folders; they remain in Git history at
`b1c433f`. The AWS client and helper jobs of
[ci.yml](../../.github/workflows/ci.yml) build the code it probed on every platform
and run the helper protocol tests. The region and config parser tests run in the
full macOS package suite, which the `macos-package` check job runs before the tag. The
spike's SDK half built dependencies the app no longer uses (AC-28). The spike used native
`ubuntu-24.04` and `windows-2025` hosted runners as test environments, not a
promised desktop support matrix. It compiled the existing region validator and
AWS config parser unchanged, ran a small Swift helper with stdin redirected
from a request file and stdout/stderr redirected to files
(`spikes/swift-portability/run.sh:30-32` at `b1c433f`), then built and loaded the then-locked AWS SDK modules and
YAML dependency in an isolated package.

This is not a GUI, complete extracted workflow or production IPC protocol.
Passing it does not prove SSO login/refresh, real SSM traffic, process
containment, filesystem security or native browser/editor integration. It proves batch command processing, not interactive IPC. The spike does not
read AWS credentials or perform service calls.

### Behavior, identity and local state

Preserve all current supported capabilities, including single-user and
identity-only multi-user DCV, tunnel-only connections, web forwards, managed
browser consent/restore, native VS Code, authorization recovery, rolling leases
and explicitly confirmed workstation replacement.

macOS keeps the browser support on the current default branch. The macOS
`BrowserDescriptor.supports` check allows Chrome in Separate Browser mode and
Zen in Separate Browser and Use My Browser modes across installed versions.
Windows supports installed Chromium-based browsers in Separate Browser mode: Automatic picks the
first of Chrome (stable, Beta, Dev, Canary), Chromium, Edge (any channel), Brave and Vivaldi; Chrome
and Edge pick their own channels. An unset browser choice is Automatic. Linux supports Chrome in Separate
Browser mode at the version pinned by its native tests. Both defer Zen, Apply Browser Setup and
Restore Browser Settings to [#38](https://github.com/vhco-pro/ssm-connect/issues/38),
as the owner decided on 2026-11-23. Until then, those actions are refused naming
the browser capability. AC-25 also applies when the required browser is absent,
its selected mode is unsupported or the Linux Chrome version falls outside its pin.

The DCV desktop is optional. The editor, web forwards and tunnel-only
connections are the primary capabilities, and they work fully against targets
with no DCV server or desktop environment and on clients without DCV Viewer.
Desktop, web and editor actions remain independent. Headless paths must not
fetch a DCV password, provision a desktop or launch Viewer.

On Windows, automatic desktop reconnect starts on its existing retry schedule. A desktop tunnel
that recovers within 15 seconds sends no disconnect or recovery notification. A reconnect still
running at 15 seconds sends a warning. A tunnel that stays down after retries stop sends an
alert even when the last retry finishes before that window. This concerns the DCV desktop tunnel.

Before any AWS call, process launch or configuration write, the core checks the
capabilities the requested action cannot work without: the Session Manager
plugin for every action, OpenSSH and VS Code for editor actions, and a supported
browser for managed browsing. A missing one produces an actionable refusal
naming it, and the action never silently downgrades to a different connection
mode. One process may run first: finding a browser on Linux runs the browser's
own `--version`, which opens no window and makes no connection, to learn whether
the installed version is supported (owner decision, 2026-11-24). A missing or
unsupported browser is then refused before anything else starts. This applies on macOS too, where a missing plugin is found today only after
sign-in, a possible instance start and an SSM session request
(`SSMConnectKit/Sources/SSMConnectKit/StateMachine/ConnectionStateMachine.swift:304-426`).
DCV Viewer is not such a capability: a desktop connection on a client
without Viewer keeps its tunnel up and shows the current warning
(`SSMConnectKit/Sources/SSMConnectKit/StateMachine/ConnectionStateMachine.swift:489-502`).

Keep stable local profile and editor authority identities. Do not copy lease
ownership, browser paths or user consent from one machine to another. Preserve
v1/v2 profile reading, canonical-save consent, unknown-field handling, revision
conflict behavior and connected-profile staging. Use native ownership,
permission and atomic-file guarantees rather than translating POSIX checks
literally to Windows. Windows and Linux helpers serialize settings writes with
an owner-only lock and check the on-disk revision under that lock. A helper
whose settings are stale refuses the save and asks the user to restart before
retrying.
Attached-file saves stage the content with owner-only access and preserve the original file's
access permissions on replacement. Windows requires ACL preservation and retains the original
under a backup name if replacement and rollback both fail. Linux removes inherited access ACLs
from the staging file and applies the original ACL when publishing. Refuse read-only files,
files owned by another user, multiply-linked files, symbolic links and Windows reparse points.

Authorization state and renewal decisions belong to the shared core.
Platform/UI adapters may open an approved sign-in URL and report interaction,
but do not own a parallel authentication state machine. Ordinary snapshots,
profiles and logs exclude credentials and tokens. Preserve explicit
password-copy behavior through a protected capability, not generic event logs.
Existing authorized SSO cache behavior is not a license to persist credentials
in profiles or new integration metadata. Desktop, tunnel-only and agent
port forwards pass the StartSession response to the bundled plugin through
its process environment, as the SSH paths already do. The command line
contains the environment variable name and non-secret request parameters.

Waking from sleep follows macOS. The macOS app calls
`ConnectionStateMachine.handleSystemWake` on `NSWorkspace.didWakeNotification`
(`SSMConnect/App/SSMConnectApp.swift:41-44`): a connected desktop whose tunnel does not
answer within 8 seconds reconnects, and a healthy one is left alone
(`SSMConnectWorkflow/ConnectionStateMachine.swift:185-191`); web forwards and the editor
keep their own recovery. Neither the Windows nor the Linux shell reports a resume today,
so their connections never get that check (review R-33). Each shell now sends the helper
a `systemWake` command when the system resumes: the WPF shell on
`SystemEvents.PowerModeChanged` with `PowerModes.Resume`, the Qt shell on logind's
`PrepareForSleep(false)` signal on the system bus. The helper runs the same
`handleSystemWake`. Web forwards and the editor need no wake command, on any platform:
after a sleep their transports have dropped, and their own recovery runs. Web forwards
see their SSH process exit and, with Reconnect automatically on, reconnect with a fresh
SSH key; with it off they stop with an error
(`SSMConnectWorkflow/WebForwardsStateMachine.swift:230-240`). The editor's lease
expires during a long sleep, VS Code's proxy then writes a recovery request, and the
helper's recovery monitor starts editor recovery
(`SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:412-439`). `systemWake` is a
shell event, not a user control, so the parity
inventory does not list it; it is admitted like any command and refused only by a busy
desktop workflow, which is then already reconnecting or connecting.

### Preservation and selective reuse

The preservation snapshot is
`ce24cf25983f05c243d0f6218e719614a48d6845`, with tree
`116eb74004527f7fe741dbadd93077e1091113fe`.
It contains all 42 source changes from the old Windows follow-up worktree.
Its parent, `33b68c1365a2ad325068190ddeb098b49467cdfe`, retains the earlier
committed port. Preservation merge
`0a38c0eae8f526c825e2f0d30d4342bcf631df48` makes both reachable from this branch
without changing the active application source tree.

Read a preserved file with `git show ce24cf2:<path>`:

| Preserved path | Reuse |
| --- | --- |
| `SSMConnectKit/Package.swift` and `Sources/SSMConnectDomain`, `SSMConnectWorkflow`, `SSMConnectAWS`, `SSMConnectMacOS`, `SSMConnectUI` below that package | Earlier Swift boundaries, injected ports and composition. Reapply to current code; do not restore the stale implementation wholesale. |
| `windows/src/SSMConnect.App/` | WPF settings, tray, profile-file UI and Windows interaction experience, after removing ownership of connection rules. |
| `windows/src/SSMConnect.Windows/` | Native ACL/file identity, process containment, launch, clipboard and startup behavior. Adapt to the selected Swift boundary. |
| `contracts/fixtures/workflows/` and Windows tests | Historical behavioral cases, negative cases and native-adapter expectations. Extend for current behavior; old passing results are not fresh proof. |
| `packaging/` and Windows workflows | Installer prerequisites, license notices and install/upgrade/uninstall lessons. Rebuild around the new artifacts. |
| `windows/src/SSMConnect.Domain`, `SSMConnect.Workflow`, `SSMConnect.Aws` | Behavioral reference and test inputs only; no second production core. |

The current macOS source and tests remain the integration baseline. Historical
evidence stays in Git, including the old spec and handoffs. Do not copy their
completed criterion marks into this revision. Previous IDs AC-01 through AC-10
remain historical; this scope starts at AC-11.

Preservation merge `57a466ab723f444de27f1d20b5430f9075f54ece` also retains
the original macOS feature histories, the older replacement draft and the
replacement acceptance-note branch. The acceptance notes at `c9c38fb` were
already ancestors of the released recovery head `7aa7d52`; they are not an
unreleased application feature. This merge changed no active source.
The older local safety snapshot `fc2edd8`, explicitly marked not for publication,
remains local and was not added to the publishable branch.

### Windows and Linux parity with the macOS interface

The owner decided on 2026-11-22 that the Windows and Linux shells offer every
user action and setting the macOS interface offers. When that was decided they
offered a subset (cited at the revision's baseline; T53 to T61 have since built
the full set):
the tray sends sign-in, connect, disconnect, stop workstation, open VS Code,
start and stop web forwards and open browser
(`linux/src/shell_controller.cpp:27-38`,
`windows/src/SSMConnect.App/Shell/ShellController.cs:57-67`), and the settings
window edits the name, SSO, account, role, region, tag and port fields with
Save, Use This Profile, Import and Set Up VS Code (`linux/qml/Settings.qml:95-107`,
`windows/src/SSMConnect.App/Shell/SettingsWindow.cs`). The helper has no command
for the rest (`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:146-168`).

The macOS surfaces are `SSMConnectKit/Sources/SSMConnectUI/MenuContentView.swift`,
`SettingsView.swift`, `ProfileEditorView.swift`, `LogView.swift` and
`AboutView.swift`. Their controls fall into these groups:

- **Connection:** Retry Authorization, the pending-changes and connection detail
  lines, the masked password with Copy Password, Reconnect, the Stop Workstation
  confirmation, and Set Up a Workstation when no profile exists
  (`MenuContentView.swift:48-103`).
- **Editor:** Open VS Code with its consent to add the SSH Include on first
  use, Reconnect Existing Workspace, Renew Editor Access, Cancel Recovery, Review Replacement
  Workstation with its confirmation, Cancel Replacement Recovery, the lease and
  recovery lines, the VS Code browser routing notes, Stop Remote Access and
  Restore Editor Setup, each with macOS's confirmation text
  (`MenuContentView.swift:105-178`).
- **Web forwards:** the state line, Turn On and Turn Off Web Forwards, Review
  Forwarding Replacement, Cancel Forwarding Recovery, Open for each local forward,
  Open Browser with its Separate Browser or Use My Browser choice, the Advanced items (Copy PAC
  URL, Reveal PAC File, Apply Browser Setup, Restore Browser Settings) and Apply
  Changes (`MenuContentView.swift:181-260`). On Windows and Linux the Zen-only
  controls (Use My Browser, Apply Browser Setup, Restore Browser Settings) keep
  macOS's availability rules and refuse naming the browser capability, with no
  configuration change, until Zen arrives there
  ([#38](https://github.com/vhco-pro/ssm-connect/issues/38)).
- **Settings:** connect automatically on launch, reconnect automatically,
  clipboard auto-clear seconds, add a blank profile, import from
  `~/.aws/config`, duplicate, delete (disabled while one profile is left; the
  first remaining profile becomes active when the active one goes,
  `SSMConnectWorkflow/ProfileStore.swift:122-133`), and the Files and attachment
  actions: Open Profile File, Export Profile, Save a Local Copy, Reload / Review
  Changes, Apply External Changes, Locate File and Detach
  (`SettingsView.swift:41-193`).
- **Profile editor:** every field of `ConnectionProfile`, including the DCV
  password secret, Open DCV Viewer automatically, connect mode, remote
  development with its remote folder, and web forwards with SSH user, SOCKS port,
  browser, browser mode, proxy suffixes and local forwards, with the same
  validation messages (`ProfileEditorView.swift:43-313`).
- **Log and About:** the connection log with Clear, and the About window.

`contracts/macos-parity.json` lists each control once with its macOS file and
symbol, the helper command it sends (or `shell` for presentation only, such as
opening the About or Log window) and the Windows and Linux control that offers
it. A check that reads the macOS views lists every control they declare (each
`Button`, `Toggle`, `Picker`, `Stepper`, `Menu`, `TextField`, `SecureField`,
`SettingsLink`, `Link`, `DisclosureGroup` and alert button, with its title or
title expression). The check fails when a recognized control has no inventory
entry or when it finds a control type on the scanner's unsupported list. It
does not detect types absent from both scanner lists. The test removes the
clipboard auto-clear entry and adds an unlisted control to a copy of a view. A Swift test checks that every listed command is in the helper's command
table; the Windows xUnit and Linux Qt drive-through tests check that every
listed control exists and sends its command, with macOS's confirmation shown
first where macOS asks. These tests fail when a recognized macOS control lacks
an inventory entry or a listed control lacks its command or shell control.

Each inventory entry also records when macOS offers the control and when it is
enabled, as the views decide it (for example Stop Workstation only while
connected, `MenuContentView.swift:94-103`; Reconnect Existing Workspace disabled
while opening and Cancel Recovery only while recovering, lines 117-122). The
shells show and enable each control from the workflow states the helper streams,
and a control that is not available cannot send its command.

Some macOS controls interrupt work in progress: Cancel Recovery, Cancel
Replacement Recovery, Cancel Forwarding Recovery, Stop Remote Access and Restore
Editor Setup. macOS offers Disconnect only while connected
(`MenuContentView.swift:94-103`), and the Windows and Linux trays follow that rule;
their cancel of a running command on Disconnect stays as a defensive protocol path. The helper runs one command per workflow
and refuses a second one as busy (`SSMConnectHelperProtocol/HelperSession.swift:108-110`),
so these controls use the protocol's cancel for the running command, as
Disconnect does since 8efc7dd (owner decision, 2026-11-22). When a command of
their workflow is running, the cancel controls send `cancel` for it; Stop Remote
Access and Restore Editor Setup cancel a running editor command first and then
run as their own command. Some of the work these controls end outlives any
command: a replacement waiting for review stays after Open VS Code has finished
(`SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:378-382`), and automatic
editor recovery starts on its own after the opening command ends (lines 412-439),
while a cancel frame only reaches a running command
(`SSMConnectHelperProtocol/HelperSession.swift:78-79`). With no command of their
workflow running, the controls therefore send a command that calls the
workflow's own cancellation, as macOS does: `cancelEditorRecovery` (Cancel
Recovery and Cancel Replacement Recovery, `remoteDevelopment.cancelRecovery()`),
`cancelForwardingRecovery` (`webForwards.stop()`), and Stop Remote Access and
Restore Editor Setup as themselves, the same pattern as the shells' defensive
Disconnect path, which cancels a running Connect and otherwise sends `disconnect`.

The command can finish in the helper while the shell's cancel is on its way: the
helper removes a command before it sends the result
(`HelperSession.swift:140-142`) and ignores a cancel for a command it no longer
runs (lines 78-79). So when the shell has sent `cancel` and the result that
arrives is not `cancelled`, it sends the control's no-command form once, which
ends whatever the finished command left running, such as a replacement waiting
for review. The original command is never sent again, and the follow-up runs
under the same admission rules as any other command. The helper's cancel ends what the command started
and sends the workflow's resulting state before the command's one cancelled
result. The inventory marks these entries as cancel-type, naming the workflow
whose running command they cancel and the command they send otherwise; the
command-table check requires that command.

Every new command runs the same shared workflow macOS calls, under the
existing admission rules: one command per workflow at a time, a command that
conflicts with the current state refused before any side effect, and exactly
one terminal result (AC-27). Profile and settings commands share the
`profiles` workflow, so a delete cannot race a save. Deleting a profile removes
its attachment record but never the attached file, as on macOS. Shell-side
requests the commands need already exist: clipboard, open URL and launch
(`SSMConnectHelperCore/ShellRequests.swift:9-28`); revealing the PAC file adds a `reveal` request
that the shell serves with the platform file manager. Shell and helper always
share a build (the handshake refuses any other), so no command reaches a helper
that lacks it, and rolling back installs an older shell and helper together.

### DCV connection file lifetime

At this revision's baseline (T50 to T52 have since implemented what follows),
SSM Connect deleted the DCV connection file 5 seconds after asking the Viewer to
open it, on macOS (`SSMConnectMacOS/DCVLauncher.swift:15-57`) and in the helper
(`SSMConnectHelperCore/ShellRequests.swift:47-72`). On ubuntu-sandbox the first
Viewer start in a fresh session took about 70 seconds and found no file (T29).
On Windows and Linux the window becomes 120 seconds (owner decision,
2026-11-22). The helper already schedules the deletion on its own task and
reports the connect at once, so Connect does not wait for the window. The file
stays `0600` in the user's own folder during the window. Two cleanup paths are
new work in this revision, because the helper has neither today: its delayed
deletion is the only removal (`SSMConnectHelperCore/ShellRequests.swift:60-77`),
its quit work runs the registered quit handlers, which clean up the desktop
tunnel, editor and forwarding resources but no waiting DCV file
(`SSMConnectHelperCore/HelperRuntime.swift:422-424`,
`SSMConnectWorkflow/ConnectionStateMachine.swift:131-140`,
`RemoteDevelopmentStateMachine.swift:83`, `WebForwardsStateMachine.swift:65`), and the orphan sweep
runs only from the macOS launch hook (`ConnectionStateMachine.swift:170-172`).
The helper's quit work removes any file still waiting, and the helper's connect
first sweeps connection files it is not itself keeping and whose modification
time is more than 120 seconds old. The helper keeps the names of its own files
until their windows end, so a clock correction cannot make the sweep delete one
early, and a killed helper's leftovers are removed by a later connect. macOS keeps its 5 seconds: its launcher waits for
the window before Connected (`SSMConnectMacOS/DCVLauncher.swift:55-57`,
`SSMConnectWorkflow/ConnectionStateMachine.swift:380-395`), and its behavior
stays within the four named preservation exceptions. The missing-Viewer message comes from
the shared workflow and names the macOS path on every platform
(`SSMConnectWorkflow/DCVLaunching.swift:22`). Windows and Linux name their own
install instead; macOS keeps its message.

### Migration, performance and release boundaries

Refactor in reviewed increments with a working macOS rollback point. Preserve
profiles and local integration metadata; do not perform irreversible migrations
or redirect healthy connections during extraction. The macOS stores keep their
keys and versions: `ssmconnect.profiles.v1`, `ssmconnect.attachments.v1`,
`ssmconnect.portableDocuments.v1` and the related settings keys
(`SSMConnectKit/Sources/SSMConnectKit/Services/ProfileStore.swift:21-25`), and the
version 1 editor recovery document
(`SSMConnectKit/Sources/SSMConnectKit/Services/EditorRecoveryStore.swift:35-39`).
State written by the refactored app stays readable by the current release, so
reinstalling it is a working rollback.

This feature sets no performance budget. Measuring the clients against the
current macOS release is a follow-up feature (owner decision, 2026-11-23,
[#37](https://github.com/vhco-pro/ssm-connect/issues/37)): its generic harness
(`scripts/perf/measure.sh`) and macOS workload are committed, and the Windows and
Linux workloads remain for it.

Versioning and publication follow the delivery standard
(`conventions/delivery.md` and `knowledge/shared-delivery.md` at the pinned docs
revision), in the same-workflow arrangement for a repository without a release
GitHub App (`knowledge/tag-driven-go-releases.md`, Same workflow or separate
workflows). One workflow, `ci.yml`, runs on every branch push and on manual
dispatch. Its checks (the AWS client tests on Linux, Windows and macOS, the helper
tests on Linux and Windows, the full macOS package suite on macOS, and the release
script tests) run first; no feasibility spike runs in CI; `vhco-pro/version-workflow` then calculates the version
with `michielvha/gitversion-tag-action` and the action's bundled GitVersion
configuration, and pushes the exact `v` tag with the run's `GITHUB_TOKEN`. It tags
only `main`, and a branch whose open PR carries the `release:preview` label, which
publishes a prerelease; every other run only calculates the version. The version
job needs every check job, and every publishing job needs the version job and acts
only on its `tagged` output, so a commit whose checks fail is never tagged. The
WPF shell tests and the Qt host, shell and parity tests run inside the Windows and
Linux jobs after the tag, as the release's own checks: one that fails every time
leaves that release without the platform's asset, and the fix releases as the next
version. The full macOS package suite runs in the `macos-package` check job before
the tag. For releases from `main`, the `macos` publishing job uses the protected
`release` environment to sign with Developer ID, notarize, staple and verify the
app. The `macos-preview` job uses ad-hoc signing for branch prereleases.
Building and testing every artifact once, before the tag, is #43. The
repository's own `gitversion.yml` is removed, so `chore` commits bump the patch as
the standard intends. Because a `GITHUB_TOKEN` push starts no other workflow, the
jobs that publish depend on the version job in the same run and act only when it
pushed a tag: a release job creates the GitHub Release for that exact tag before
any platform builds; at the pre-extraction baseline `release.yml` created the
release only after the macOS build (`.github/workflows/release.yml:34-88`). A
separate `preview.yml` reruns the branch's CI when the label is added, as adding a
label pushes nothing. `ci.yml` runs one at a time per ref, as the shared example
sets: on `main` a new run queues and never cancels one in progress; on a branch a
new push cancels the older run, so a prerelease cancelled partway stays partly
published, or is completed as below. Separate macOS, Windows and Linux jobs then each build and
upload only their own assets. A failed platform job leaves
its asset missing without blocking the others. Releases are created without GitHub's latest mark. A separate latest-mark job,
needing the stable macOS job, sets it once the ZIP is uploaded, unless a newer release
already has a macOS ZIP; it runs in a repository-wide `release-latest`
concurrency group that queues rather than cancels. Because runs of `main` are
serialized per ref, the only late older run is a Re-run failed jobs attempt after a
newer run has finished, and the queued group and the newest-with-ZIP rule leave the
newer release latest then too, so
Homebrew's sync, which reads the latest release, always finds a ZIP and a late
older macOS build never displaces a newer one. Published assets never change:
rerunning a job uploads only assets that are still missing, and a bad asset is
fixed by releasing a new version, so Homebrew and WinGet checksums stay valid.
A job that failed for a transient reason is retried with Re-run failed jobs,
which keeps the run's tag and commit; Re-run all jobs finds the tag already pushed
and releases nothing, as the shared example describes, and a failure that needs a
code change releases as the next version. A rerun joins the ref's concurrency
group again, so it is started only while no other run of that ref is queued or
running; while one is, the older run waits, and is re-run with Re-run failed jobs
once that run has finished. The delivery convention's fresh dispatch on the current
head does not recover a run here, because a dispatch at a head that already has its
tag releases nothing. A manual dispatch on a labelled branch
may set `fail_job` to fail one platform job at its start, on a prerelease and on
the run's first attempt only, to show the others still publish; Re-run failed jobs
then publishes the missing asset. Such a dispatch tags only a head that no earlier
run tagged, such as a `[skip ci]` commit pushed to the labelled branch. The macOS job keeps
[release.sh](../../scripts/release.sh), the ZIP and the Homebrew cask. New
helper/framework artifacts must be bundled, licensed and signed with the
application. The Windows job builds a per-user WiX MSI on a native runner and
uploads it; a separate WinGet submission job, needing the Windows job, then
submits a manifest for `VHCo.SSMConnect` whose SHA-256 matches that MSI, for
stable releases only. The Linux job builds `.rpm` and `.deb` packages for
the matrix and uploads them. Each needs
prerequisite checks and install/upgrade/uninstall verification on its target.

Installing, upgrading or removing never interrupts a running client without the
user agreeing. The Windows MSI uses Restart Manager to ask the user to close SSM
Connect; closing ends its connections cleanly, and declining ends the install
with nothing changed. On Linux a package upgrade or removal does not stop a
running client: its established connections keep working until the user quits.
Before launching the helper, the plugin or the editor proxy, the launcher checks
the exact file it is about to start: each bundled executable carries its build
ID, and each build records the expected hash of its bundled plugin. A mismatched
or unreadable file is refused, so a half-replaced or interrupted install does not
start a mixed build, apart from the check-to-start instant described below. An action whose files were replaced is refused with "SSM
Connect was updated; restart it", and one whose files were removed with "SSM
Connect was removed; quit it", instead of failing on a replaced or missing file.
During a partial upgrade, an action that uses only unchanged files of its own
build may still proceed on that build. After the upgrade completes the same rule
holds: an action is refused exactly when a file it would start differs from its
build, so a new connection through the running old helper still proceeds when
the upgrade left the bundled plugin byte-identical. A running helper keeps
serving commands that launch nothing new. A file replaced in the instant between its check and
its start is outside this check: a helper swapped in then is refused at
handshake, the proxy checks its own build once it runs, and a plugin swapped in
then runs the newer bundled plugin, whose command-line interface the helper and
proxy already use. The editor proxy, which VS Code starts without the shell or helper,
applies the same rule: each lease records its owner's build, and a proxy whose
own build or plugin hash differs refuses a new channel before any AWS call and prints the
"updated; restart it" message for VS Code to show. After removal the proxy is
gone, so VS Code's SSH reports that it cannot start the connection. Established
channels continue. The Windows uninstaller asks through Restart Manager, like the
installer.

Uninstalling removes the installed program files and transient transport
artifacts (helper units, leases and temporary files). Profiles, settings,
browser profiles, routing and restore files stay, as the browser feature
requires after exit (`docs/specs/browser-bootstrap.spec.md:231-247`), so a
reinstall continues where the user left off.

A failed MSI rolls back. An MSI upgrade that fails or is cancelled while it
installs leaves the prior version installed and still registered as the product
the next upgrade replaces, so that upgrade does not install beside it and
uninstalling afterwards leaves no program files (owner decision, 2026-11-23).
Run from the user's own session, as users install, a rollback cannot rewrite
per-user registration: Windows Installer secures each product's registration key
to Administrators and SYSTEM, and the rollback runs with the user's unelevated
token. So the MSI removes the prior version only after it has installed and
registered itself (`RemoveExistingProducts` after `InstallFinalize`): before that
point a rollback has no registration of either version to restore or remove.
Nothing of the package runs between the new version's registration and
`InstallFinalize`, where only Windows Installer's own publishing steps run.
Two failures remain that the same limit makes unrecoverable by the installer: a
failure in Windows Installer's publishing steps after the new version registers itself leaves that registration
behind, so the prior version keeps working but retrying, a later upgrade and
uninstalling are refused; and a failure while removing the prior version, after
the new one has committed, leaves the new version installed and working while the
prior version loses its registration and its files stay behind after uninstalling.
These are a known limit with no recovery claimed: the install guide asks a user
whose next upgrade is refused after a failed one to report it (owner decision
after review R-37, 2026-11-24). Cancelling at the Restart Manager
prompt happens before anything changes and leaves the prior version as it was. A failed `.rpm` or `.deb` install is repaired by
installing the package again with dnf or apt; the install guide says so, and
the packages' maintainer scripts only run non-fatal desktop and icon cache
refreshes. Profiles, settings and other persisted state live outside the
package, so neither a failed install nor its repair changes them. Do not resurrect old release workflows as if they publish the new
core, or change macOS signing claims through this refactor.

## Acceptance Criteria

- [ ] AC-11: Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
      Evidence: 2026-11-24, all four platforms run the shared Swift targets: `scripts/check-boundaries.sh` reports SSMConnectDomain and SSMConnectWorkflow ok (T6 to T8, T10, T13), and the shared layers and helper build and pass their tests on ubuntu-24.04, windows-2025 and macos-15 (run 44934635180, T15), natively on w11-sandbox and on MacBook-Pro (T16, T47, T48). macOS links the core in-process: its menu drove the extracted core in T27, with the package suite at 381 tests. Windows: the WPF drive-through sent all 13 tray and settings actions to the helper as commands (T20), and T61 passed 28 of 28 tests, the inventory drive-throughs among them. Fedora 43: the Qt drive-through sent all 13 commands (T25), and parity_test passed (T59). Ubuntu 24.04: the Qt shell tests passed in the Linux release job (T26) and on Qt 6.4 (T69, T75). T31's inspection found no AWS call, endpoint or workflow logic in the shell source (2,327 lines of C# and C++ when T31 inspected it; at 3ed75d1, 4,457 non-test lines with no AWS call or endpoint, as R-44 found); the helpers carry SSMConnectAWSClient (about 2,100 to 2,300 symbols) and the shells none. Not established: No single drive-through runs the macOS app and a Windows or Linux shell against the same implementation together. The proof for macOS is the package suite plus T27's menu run.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-12: Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
      Evidence: 2026-11-24, multi-user desktop only. macOS (T27): Connect reached connected in 9 s, the agent ensured the user's session, and DCV Viewer held three established channels through the tunnel; Disconnect ended the plugin and freed the port (T36's live run also received DCV credentials from an identity token). Windows 11 (T28): tray Connect reached connected in about 7 s and launched the Viewer, which showed the authenticated desktop after Trust and Connect; Disconnect ended the plugin. Fedora 43 (T29): Connect reached connected with the plugin on the local port; AWS's Viewer package cannot install on Fedora 43 (ICU 67), so no Viewer launch was tested. Ubuntu 24.04 (T29, T52): Connect started Viewer 2026.0.14555; after the first cold start missed the file, later Connects and T52 opened the desktop. Single-user mode rests on `ConnectionStateMachineTests` (passing on the Mac in T13 and T51) and the recorded fixtures, by owner decision. Not established: readiness failure and retry, and agent rejection without a shared-identity fallback, were not exercised natively on any platform (T27 lists them as not exercised on macOS; T28 and T29 record neither); authenticated Viewer access on Fedora 43; any native single-user connection (owner decision, 2026-11-23). On 2026-12-04, the Windows preview selected an available local port for the multi-user agent even with local 8444 occupied in the sandbox fixture. The installed preview on win-main authenticated, reached Connected and recorded that the agent ensured the user session. These checks cover earlier failures to bind the local ports.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-13: Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
      Evidence: 2026-11-24. macOS (T27): with DCV Viewer moved aside, Connect stayed connected with the missing-Viewer message and no Viewer; web forwards served the dashboard through 4466 and an outside site through SOCKS 11080 (HTTP 200 each); Open VS Code launched VS Code through the bundled proxy. Windows 11 (T28), Fedora 43 and Ubuntu 24.04 (T29): web forwards reached the workstation's dashboard through the 4466 forward and SOCKS 11080, and SOCKS reached outside sites; Remote-SSH reached the remote server through `ssm-connect-proxy` on each (Ubuntu with `--ozone-platform=wayland`, as headless VS Code could not open a window otherwise). On Fedora the Viewer cannot install, and the desktop tunnel stayed up without it. Tests: `CapabilityPreflightTests` keeps the tunnel with the current warning when the Viewer is missing (T12, T13), and the helper tests drive web forwards and the editor with fake services (T48). Not established: every native run used the owner's multi-user workstation, which has a DCV desktop, so no run was against a target with no DCV server or desktop environment. No native run records a count of zero password, provisioning or Viewer operations. The headless flows ran from a client without a Viewer only on macOS (Viewer moved aside) and Fedora 43, and a concurrent-capability repeat is not recorded as a separate check.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-14: Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
      Evidence: 2026-11-24. Tests: `PersistedStateCompatibilityTests` reads the profiles, settings and editor intent v0.7.1 wrote, and `ProfileStore` and `EditorRecoveryStore` write them back under the same keys and versions (T11, 315 tests on the Mac). The helper tests keep the attached file's bytes on delete and give a duplicate a new identity (T55). The macOS package suite passed 381 tests (T27). macOS (T27): after the upgrade and the rollback to 0.7.1, the profiles, attachments, portable documents, settings, active profile and last instance ID were byte-identical. Windows 11 (T28): the first save of an attached `workstation.json` was refused for consent and then written (38248d3, afcdea1). Fedora 43 and Ubuntu 24.04 (T29): on an attached 0640 copy, the first save was refused for consent; with consent the file was replaced through a rename, kept 0640 and left no temporary file; after an outside change the save failed with fileConflict and left the file untouched; applying the file's changes loaded its version. Ubuntu also refused a second import of the same file. T62 ran Open Profile File, Attach, Reload / Review Changes, Apply External Changes, Export and Detach on all three. The Save race, unknown-field retention and v1/v2 cross-import are covered by "CFG-07: External edit races GUI Save", "CFG-04: Stored GUI save and re-export retain unknown optional fields" and "CFG-03: Shared v1/v2 contract and migration fixtures", which passed in the macOS package suite of CI run 45588343109 (review R-56). Not established: on Windows only the consent-gated save is recorded natively, not a conflict; macOS attached-file saves were not run natively and rest on the ProfileStore tests (T27).
      Evidence: R-65 at `968df6f` returned not met.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-15: One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
      Evidence: 2026-11-24. Tests: `ClientAuthProviderTests` (7 tests) passed in swift:6.4.2-noble, on w11-sandbox and on MacBook-Pro (T47): cache reuse, refresh into the same file, fallback to sign-in after a rejected refresh, and the device grant. T36 ported the SDK scenarios, among them offline and cancelled refresh, a revoked token and a rejected device grant. macOS (T27): the build renewed the SSO token through the refresh grant without asking to sign in (cache rewritten 0600); T36's live run signed in through the device code. Windows 11 (T28): an expired access token was renewed silently; once the Identity Center session ended, the refresh grant was refused (400 InvalidRequestException), the tray read "Sign in required" (6dc219d), and Sign In with SSO completed and Connect reached connected. Fedora 43 (T29): silent renewal, and Sign In with SSO ready after 27 s. Ubuntu 24.04 (T29): Sign In with SSO ready after 37 s, and the refresh grant sent by the connect flows. T66: Retry Authorization with SSO unreachable made one more attempt on all three. The T5 spike cancelled a sign-in poll on Fedora and Windows. Not established: resuming a pending action natively (only the helper test in 6dc219d shows it); a native profile change or Stop during authorization; a rejected refresh on macOS, Fedora or Ubuntu; and an explicit check that healthy established transports keep their target and authorization context.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-16: Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
      Evidence: 2026-11-24. macOS (T27): Chrome 158.0.8127.37 and Zen 1.24.3b in Separate Browser mode each used their own 0700 profile folder with a PAC that sends only the private suffix through SOCKS 11080 and everything else direct (Zen's `failover_direct` false); in Use My Browser mode on a scratch Zen profile, Apply was refused while Zen ran, then wrote only the owned proxy preferences, Open Browser launched Zen on that profile, and Restore removed them. On the reconciled branch, macOS keeps the product and mode check from main. The BrowserBootstrapTests case for upgraded versions checks Chrome and Zen with values outside the old pins. Windows 11 (T28): Chrome 158.0.8127.37, now pinned, opened in its own protected profile folder with that PAC, the user's Chrome profile and the system proxy untouched (8355af1). Ubuntu 24.04 (T29): Chrome 158.0.8127.36, pinned in af0e2d1, opened in its own 0700 profile folder with that PAC, and Chrome's default folder gained only its crash report folder (after the 4b4f38b hang fix). Zen's actions on Windows and Linux refuse naming the browser (T57, T67, T68), and an unsupported Chrome is refused on Linux (T79). Not established: Fedora 43 has no supported browser installed (its Zen is a Flatpak, Chrome is absent), so its AC-16 row did not run. Policy and ownership refusal on Windows and Linux, and transport loss with private suffixes failing closed on any platform, are not recorded. Zen on Windows and Linux is deferred to #38.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-17: Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
      Evidence: 2026-11-24. Tests: `LeaseOwnerTests` (T16) and `EditorProxyTests` (T49) passed in swift:6.4.2-noble, on w11-sandbox and on MacBook-Pro; they refuse an expired lease, a lease of another build and a lease whose owner is gone before any AWS call. A helper test with fake services starts recovery for an expired lease and ends with the editor active (T76). macOS: T36's live probe carried three concurrent SSH channels through the proxy, opened a channel after 65 s, ended a held channel when its lease was removed and reconnected with a renewed lease; Open VS Code launched VS Code through the bundled proxy (T27). Windows 11 (T28): Remote-SSH connected through `ssm-connect-proxy` (after 814716e), and VS Code kept running after Quit and the installer's Close. Fedora 43 and Ubuntu 24.04 (T29): Remote-SSH resolved the host through the proxy and connected. T62 exercised Renew Editor Access, Stop Remote Access and Restore Editor Setup natively on all three. Not established: the row's Windows and Linux scenario (VS Code started closed, unsaved content, helper killed, VS Code still running and recovery through the replacement helper) is not recorded. Concurrent windows, dirty buffers, replacement and recovery, reopening the original workspace authority and the host-key check are not recorded natively on any platform (T27 lists them as not exercised on macOS). VS Code outside the job object or unit rests on the host tests (T19, T24). On 2026-12-04, the owner confirmed the installed Windows preview opened the VS Code Remote SSH workspace on workstation-mu in the configured code folder. The 48 Windows shell tests passed on w11-sandbox, including the helper launch request for Code.exe.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-18: Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
      Evidence: 2026-11-24. macOS: Disconnect ended the plugin and freed the port, and a normal Quit with the desktop, web forwards and the editor active left no plugin, ssh or proxy process (T27); a `kill -9` leaves the plugin, ssh and key folder running, as 0.7.1 does, which is #39's scope. T81's failing-first tests pass on the Mac (52 tests in 3 suites) and fail with the teardowns removed: the quit handler's shutdown ends the plugin and ssh, a profile change during a connect ends its tunnel, Turn Off Web Forwards while starting ends the ssh, and a dead-tunnel wake ends the original tunnel (also in the helper, swift:6.4.2-noble). The editor controls rest on LEASE-05, UPGRADE-05 and REBUILD-09, in the macOS package suite that passed 381 tests (T27). Windows 11 (T28): Quit with everything active left no helper, plugin, ssh, proxy, key, lease or connection file (5e010aa); killing the shell by PID ended the helper and every descendant, started no replacement, and left VS Code and the Viewer running; a normal and a forced sign-out left no key or lease (d00c87f); Disconnect during Connect reached disconnected within 2 s with no plugin (8efc7dd, 3ded8ec). Fedora 43 and Ubuntu 24.04 (T29): Quit left nothing behind; with the helper SIGSTOPped, killing the shell ended its unit and the plugin (0.33 s on Fedora, 351 ms on Ubuntu); stopping the shell's scope as logout does took 324 ms and 332 ms and left no key, lease, process or unit; on Ubuntu a cancelled connect (after 65218a5) and Disconnect during tunneling left no plugin. Wake: the helper's `systemWake` reconnects a dead tunnel and leaves a healthy one (T70, T71), web forwards and editor recovery after a sleep pass with fake services (T76), all three in swift:6.4.2-noble and on w11-sandbox; the WPF shell (T72, T73, w11-sandbox) and the Qt shell (T74, T75, Fedora's and Ubuntu's Qt) send exactly one `systemWake` on resume. Not established: T65 was not run and moved to #40, so the Ubuntu suspend with an RTC wake alarm and the desktop, web forwards and editor connected remains open. On 2026-12-04, `powercfg /a` on w11-sandbox reported no S0 low-power idle, S1 to S3 standby, hibernation or hybrid sleep. Windows sleep rests on the tests by owner decision. macOS cancellation, logout and sleep rest on tests by owner decision (T27 did not exercise them). On Windows the cancel was not shown with the plugin already running. A helper killed with SIGKILL leaves its key folder, and a killed shell on Windows leaves two keys and a lease; the evidence says these grant nothing, because the lease owner is gone and a pushed key is accepted for 60 s. T87 and T90 (2026-11-25): `stopWhileStartingEndsSSH` waits for the ssh start to begin instead of a fixed 100 ms, and every macOS-suite wait has a 10-second deadline, so the quit and stop tests pass on hosted macOS runners (CI runs 45489598354 and 45588343109).
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not met.
      Evidence: R-67 at `54049c2` returned not verified.
      Evidence: 2026-12-05, native Fedora 43 SystemdContainmentTest killed the shell inside a surviving terminal scope with its helper stopped. Its helper and synthetic transport ended within 10 seconds, and the original terminal scope stayed active.
      Residual: #40
- [ ] AC-19: Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
      Evidence: 2026-11-24. macOS (T27): none of the cached access token, refresh token or client secret appeared in the preferences, Application Support, two hours of the app's unified log, any process's arguments or the temporary folder; folders are 0700 and files 0600. Windows 11 (T28): every file and folder in the state folder has a protected DACL granting only the user, and the SSO cache is now written owner-only (0ac4662, seen failing first); the tokens appeared in none of 16 helper frames, the diagnostics or 60 owned files; a temporary second local user was denied reading the settings, lease, PAC, SSO cache and a temporary private key, and listing the state and cache folders. Fedora 43 and Ubuntu 24.04 (T29): the same search found no token or secret in settings, state, the shell's log, the journal or process arguments; SSM Connect's folders are 0700 and its files 0600, apart from ssh's `known-hosts` (0644 in a 0700 folder) and Chrome's own files inside the 0700 managed profile folder. Adapter tests refuse a widened ACL and a junction on Windows (T17) and a symbolic link or another user's file on Linux (T22). Not established: the native searches looked for the real cached tokens rather than seeded synthetic secrets. Cross-user access was tried natively only on Windows. File substitution and stale-owner or stale-generation cases rest on the adapter and lease tests (T16, T17, T22), with no native run recorded.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-20: The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
      Evidence: 2026-11-24, macOS only. The release build (`scripts/release.sh`, 0.1.0, ad hoc signed) replaced 0.7.1 on MacBook-Pro, and the package suite passed 381 tests (T27). Driven through its menu: multi-user Connect, the missing-Viewer warning, web forwards, Open VS Code through the bundled proxy, Stop Workstation and a later start, silent SSO renewal, Chrome in Separate Browser and Zen in both modes, normal Quit cleanup, secrets and permissions, and the plugin-missing refusal (T27; also the e574f96 run of 2026-11-22). T36's live run covered sign-in, the desktop, web forwards and editor channels on the client. The named exceptions are covered by the AC-28 parity tests (T37, T39, T35), T46 (China STS host, single attempt) and T12 and T13 (preflight). The release artifact contains no SDK, CRT or Smithy module (T31). Not established: readiness failure and agent rejection, concurrent editor windows, dirty buffers, replacement, attached profile files, and macOS cancellation and logout were not exercised natively (T27), and the single-user desktop rests on fixtures by owner decision.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-21: Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
      Evidence: 2026-11-24. Windows 11 (T28, T63, T77, T78, T80): with a desktop connected, the full-UI MSI upgrade and the removal each offered only Close SSM Connect and Cancel; Cancel exited 1602 and left the prior version installed and connected, and Close installed or removed it (exit 0) with VS Code and the Viewer still running. `winget install --manifest` installed t28.7 and upgraded the prior candidate; the upgrade's missing runtime files were fixed in 2bc0375, and `winget uninstall --manifest` removed the install once the manifest named the product code (9627abf). On MSI t62.7, with RemoveExistingProducts after InstallFinalize, every `Test-Package.ps1 -Install` check passed over SSH and every `-Install -Interactive` check passed from the signed-in session: the schedule check, no custom action between RegisterUser and InstallFinalize, the failure just before RegisterUser (1603 after InstallFiles, rollback, prior copy still registered, next upgrade replacing it, uninstall leaving no folder and no product), and Restart Manager's Cancel (1602). The prior copy whose removal fails left the new version installed, registered and starting; from the session the new version's uninstall left the program folder, the known limit (T78). The README asks users to report a refused upgrade (T80). Fedora 43 and Ubuntu 24.04 (T26, T29): `dnf install` and `apt install` upgraded the prior candidate through t29.8, each reporting its build; `test-packages.sh` found no maintainer scripts, installed over an older package in clean containers with dependencies resolved, started the shell, and uninstalled leaving the user's settings. Not established: on Linux, an upgrade or uninstall while a prior version runs an active connection (the established connection kept, "updated; restart it" and "removed; quit it" refusals, the byte-identical plugin case, the replaced proxy, the refused replacement launch), the paused upgrades with only the helper or only the plugin replaced, a helper swapped between check and start, and the forced failed `.rpm` and `.deb` install with its reinstall repair. Nor are a `winget install` of the final MSI (the WinGet runs used t28.7) or the artifact hashes.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not met.
      Residual: #40
- [ ] AC-23: Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
      Evidence: 2026-11-24. Feasibility (T4, T5, T44): on Fedora 43 and Windows 11 Pro 10.0.26300 with the AWS client at 4d200df, the helper at 4f5bb88, Swift 6.4.2 (Linux) and 6.4.3 (Windows) and plugin 1.2.814.0: interactive SSO with a refresh token, role credentials, STS identity, DescribeInstances, StartSession with a port forward carrying a TLS 1.3 handshake with the workstation, token refresh, cancelled sign-in and tunnel start, and no plugin left after `stop` or `quit`. Final UI and core integration: Windows 11 (T28) ran the desktop with the Viewer, web forwards, the editor, silent renewal, rejected refresh with Sign In with SSO, stop and start, quit, sign-out and helper loss; Fedora 43 and Ubuntu 24.04 (T29) ran the desktop, web forwards, the editor, Sign In with SSO, silent renewal (Fedora), stop and start, containment and sign-out on the installed packages; T62 and T66 exercised the parity controls on all three. Not established: the Ubuntu suspend (moved to #40 with T65), GetSecretValue (fixtures, by owner decision), and the feasibility records cover Fedora 43 and Windows 11, not Ubuntu 24.04. The Fedora and Ubuntu runs used headless Plasma and GNOME sessions, so the Viewer launch (Fedora), a managed browser (Fedora) and VS Code's default window (Ubuntu) were not shown there.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-24: macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
      Evidence: 2026-11-25, through ci.yml (T83 to T85, T88 to T90): labelled runs on PR #41 published each platform's assets to a prerelease created without the latest mark (v0.8.0-feat-shared-swift-core.2, .5 and .6 each with the macOS ZIP, the MSI, the Fedora 43 RPM and the Ubuntu 24.04 DEB and their checksums), the macOS job building and verifying the signed app, the Windows job testing the shell and installing, refusing and removing the MSI, and the Linux job testing the shells and installing, upgrading and removing both packages. With the macOS job failed on request (run 45511732574, v0.8.0-feat-shared-swift-core.4) the Windows and Linux jobs still published, and Re-run failed jobs published the missing ZIP; v0.7.1 stayed latest throughout. A branch prerelease's RPM version is RPM-legal (T88). Not established in these runs: the Homebrew sync and installs, WinGet installs after a rerun and WinGet submission (prereleases skip it), and platform jobs finishing at the same time. Earlier, under the replaced release.yml (2026-11-24): T21: `release.yml` creates the tag and release with `--latest=false` before the platform jobs; in run 44963791951 (`v0.0.0-t21.6`, f9653b9) every job passed, the unpacked MSI held the shell, helper, proxy, runtime, plugin and every notice, and the manifest pinned the MSI's hash. A rerun after the `.sha256` was deleted kept the published MSI and uploaded only a byte-identical checksum. In run 44949116397 `macos-latest` left v0.7.1 latest, because a newer release had a ZIP. T26: in run 44973381483 (`v0.0.0-t26.1`, `fail_job=macos`, 8653fb9) the macOS job failed while the Windows and Linux jobs published the MSI, RPM and DEB with checksums, v0.7.1 stayed latest, and a Linux rerun uploaded only the missing RPM checksum, byte-identical. The packages carry every file, notice, build marker and plugin hash. T31: on 2026-11-24 each release path was rebuilt on its own (macOS ZIP through `scripts/release.sh`, MSI t62.7 with a validated WinGet manifest, t62.8 `.rpm` and `.deb`).
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-25: An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
      Evidence: 2026-11-24. Tests: `CapabilityPreflightTests` refuses each missing plugin, OpenSSH, VS Code and browser by name with no recorded AWS call, launch or write, and keeps the tunnel with the warning when the Viewer is missing (T12, T13). `BrowserPreflightTests` runs the real Linux discovery behind the helper's preflight: an unsupported Chrome is refused naming the browser, the only recorded start is `--version`, and the test fails with the preflight removed (T79, swift:6.4.2-noble and the Fedora 43 image). macOS (T27): with the bundled plugin removed, Connect, Turn On Web Forwards and Open VS Code were each refused naming the Session Manager plugin, with no sign-in or AWS step in the log, no child process and no configuration change; with the plugin back the positive control signed in. Windows 11 (T28): the same three refusals under an audited Windows Firewall block logged no connection attempt, started no process and changed no file, and a positive-control helper that sends the STS identity request first logged one blocked attempt (event 5157). Fedora 43 and Ubuntu 24.04 (T29): the same three refusals showed 0 network connects, 0 processes started and 0 configuration files changed under strace of connect and execve with files hashed, and the positive control traced the connects (33 on Ubuntu). Not established: Linux used strace rather than the row's network namespace with a logging proxy, and its positive control was the trace with the plugin in place, not a build that sends the STS request before refusing. The macOS check read the app's log rather than an operating-system connection log. Only the plugin was removed natively; the other capabilities rest on the tests.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-26: Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
      Evidence: 2026-11-24, macOS. Tests: `PersistedStateCompatibilityTests` reads the v0.7.1 fixtures and has every writer (`ProfileStore`, `EditorRecoveryStore`, `BrowserBootstrap`) write them back in the same keys and versions (T11). Native (T27, 2026-11-22): the build from e574f96 over 0.7.1 showed the same menu state. `brew reinstall` of 0.7.1 then showed it too and carried Open VS Code through its own proxy. Against the backup, the profiles, attachments, portable documents, settings, active profile and last instance ID were byte-identical, and the editor recovery document had the same keys and values. Native (T27, 2026-11-24, in the owner's account with backups and a scratch Zen profile): 0.7.1 reinstalled read the profiles, editor lease and recovery notice the build wrote. The preferences, restored through `defaults import` with the app quit, compared identical after 0.7.1's relaunch, and `~/.ssh/config` was unchanged. Not established: a byte comparison of the restored app and Application Support folders, and a preferences comparison right after the import, are not recorded. Natively, 0.7.1 reading the build's browser routing and ownership records, and its consent, conflict and restore behavior after the rollback, are not recorded; T11's tests cover those writers.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-27: On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
      Evidence: 2026-11-24. Tests: `ProtocolTests` (14) passed on ubuntu-24.04, windows-2025 and macos-15 (run 44934635180), on w11-sandbox and on the Mac (T15). Windows `HelperHostTests` (12) passed three runs in a row on w11-sandbox (T19), and the Linux host tests (10) and systemd containment tests (6) passed three runs in a row on Fedora 43 (T24). Between them they cover handshake refusal of another build, one terminal result, "core stopped" without a resend, one automatic restart and its re-arm, heartbeat and cancel limits, single instance, and the helper container emptied before a replacement. Windows 11 (T28): the helper owns no TCP or UDP endpoint and no named pipe; killing the shell ended the helper and every descendant with no replacement; killing the helper 3 s into a connect started one replacement and no plugin in the next 40 s, and a second kill left the core unavailable until Retry Core. Fedora 43 and Ubuntu 24.04 (T29): with the helper SIGSTOPped, killing the shell ended its unit, the helper and the plugin. Not established: on Linux, no native check of the absence of a named pipe or socket, a second launch focusing the first, or a helper-only kill is recorded. On either platform, a native helper kill during an established transport with the shell running, and a native count of exactly one StartSession, are not recorded. Heartbeat and handshake failures natively rest on the host tests.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not met.
      Evidence: R-67 at `54049c2` returned not met.
      Evidence: 2026-12-05, Fedora 43 HelperHostTest refused automatic or manual replacement and deferred quit until systemd confirmed cleanup. Both failed and timed-out query fixtures passed.
      Residual: #40
- [ ] AC-28: Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
      Evidence: 2026-11-24. Tests: the SigV4 suite (76 vectors) passed on Linux, the Mac and windows-2025, ubuntu-24.04 and macos-15 (run 44688246120, T33). The SDK-recorded fixtures cover 98 endpoint resolutions, 14 requests, 14 retry scenarios and 27 errors (T37 to T40), plus clock skew (10 scenarios, T42) and the retry quota (5 scenarios, T45). The client passed them at 86bfb71 (run 44824516033, T35) and, with skew and quota, at 4d200df (33 tests, run 44898603627, T43) on all three runners. The STS identity request uses the client's transport, the `amazonaws.com.cn` host in China and one attempt (T46). macOS switched to the client, `swift package resolve` removed 24 pins, and the resolved graphs pin only swift-asn1, swift-crypto and Yams (T36, T31). The SDK appears only in the FixtureRecorder tool, and no SDK, CRT or Smithy name occurs in the macOS app, the t29.8 `.deb` and `.rpm` or the t28.22 MSI files (T31). Native requests: macOS sent RegisterClient, StartDeviceAuthorization, CreateToken, GetRoleCredentials, DescribeInstances, DescribeInstanceInformation, StartSession, SendSSHPublicKey, the presigned GetCallerIdentity, StopInstances and StartInstances (T27, T36). Windows 11 sent the same (T28). Fedora 43 and Ubuntu 24.04 sent all but GetCallerIdentity as T29 lists them, and on Ubuntu the connect after StartInstances failed on the plugin's 15-second port wait, the same wait macOS has. Not established: GetSecretValue rests on its fixtures and client tests by owner decision. T29's request list does not name GetCallerIdentity for Fedora 43 or Ubuntu 24.04.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-29: On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
      Evidence: 2026-11-24. `check-macos-parity.mjs` finds "107 controls, all in the inventory" and fails for a removed entry, an unlisted control and an unknown control type (T53). The helper's command table holds every inventory command, with the macOS rules and the no-command cancel forms covered by helper tests (T54 to T57, 50 helper tests in swift:6.4.2-noble). Zen's two actions refuse naming the browser (T67, T68). Windows: the WPF parity tests passed 28 of 28 on w11-sandbox (T61). Fedora 43: the Qt parity_test passed its five cases (T59), and T69's interaction tests typed into all 21 editor fields and changed the pickers (Fedora Qt and Ubuntu Qt 6.4). Native passes on w11-sandbox (MSIs t62.3 to t62.6), Fedora 43 (t62.1 to t62.7) and Ubuntu 24.04 (t62.6, t62.7) exercised each new control once and fixed the defects found (T62). Retry Authorization and Set Up a Workstation ran natively on all three (T66). Not established natively: Copy Password, Reconnect Existing Workspace and the replacement and recovery controls rest on the parity and helper tests, Apply Browser Setup and Restore Browser Settings are deferred to #38, Linux keyboard input rests on T69, and Ubuntu's portal file pickers were not driven. Fedora's Open Browser started no browser because Chrome is not installed, and on w11-sandbox launched URLs opened no browser window. The parity_test runs recorded are on Fedora's Qt; on Ubuntu's Qt 6.4 only shell_test is named (T69, T75).
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-30: On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
      Evidence: 2026-11-24. Helper tests (T50, T51) pass in swift:6.4.2-noble (43 helper tests) and on w11-sandbox (40): the default window is 120 s, connect reports connected while the file exists, the file is gone after the window, stdin EOF removes a waiting file, a connect sweeps a leftover older than the window, and a second connect or a five-minute clock change keeps the first file until its deadline. The missing-Viewer message names the Windows MSI or the Linux packages. On the Mac the unchanged macOS launcher (5 s) and message tests passed (39 tests in 3 suites, T51). Ubuntu 24.04 (T52, t29.9): after the headless GNOME session was restarted and the page cache dropped, tray Connect reached connected after 28 s; the connection file stayed until about 120 s after the launch and was gone at the next sample; the Viewer showed the desktop with no copied file. Not established: in T52 the Viewer started within seconds, so the 70-second cold start of T29 did not recur, and a Viewer that slow opening the desktop rests on the 120-second helper test.
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.
      Residual: #40
- [ ] AC-31: Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
      Evidence: 2026-11-25. ci.yml calls version-workflow at a released commit (c30d3b5, v0.1.3) with no `config-file-path`, `gitversion.yml` is gone and no workflow calls GitVersion or `gittools/actions` directly (T83, T89). `scripts/release/test-release-assets.sh` passes its graph check, which rejects copies of ci.yml with a check missing from version's needs, a publishing job not needing version or lacking the tagged gate, `always()`, a non-publishing job after version, a filtered or non-macOS `macos-package` job (T83), `continue-on-error` on a check job or its steps, a publishing gate widened with `||` (T91), an `if` on the version job or on a check job's `run` step (T92), and workflow permissions other than `contents: read`, a check job with a write permission or an environment, a check job calling a reusable workflow, or any reference to secrets, in any letter case, outside the publishing jobs (T93 to T95). The check reads only ci.yml: what a called workflow or action does is guarded by code review. By owner decision, what each test command does is guarded by code review, not by the check. On PR #41: an unlabelled run tagged nothing (45489598354); labelled runs tagged after every check passed and published only the tag they pushed (45495839464, 45588343109); a run whose macOS package suite failed pushed no tag (45585768768), nor did runs whose check job was cancelled (45495839464 and 45588343109 attempt 1); and a second run at an already tagged head tagged nothing (45599528915). The full macOS package suite passes in `macos-package` (T87, T90).
      Evidence: R-65 at `968df6f` returned not verified.
      Evidence: R-66 at `7ffb1f0` returned not verified.
      Evidence: R-67 at `54049c2` returned not verified.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-11 | Boundary checks and common-core tests on each OS, plus a native UI command/event drive-through proving the macOS app (in-process) and the Windows and Linux shells (through the helper) invoke the same Swift implementation. Inspect the built dependency graph for duplicate production workflows. |
| AC-12 | On each supported native DCV target, connect in multi-user mode, exercise readiness failure/retry and agent rejection, and verify authenticated Viewer access plus cleanup. Rejection must not fall back to a shared identity. Single-user mode, which fetches the DCV password through GetSecretValue, rests on `ConnectionStateMachineTests` and the recorded fixtures, as no single-user workstation resolves for a native run (owner decision, 2026-11-23). |
| AC-13 | On each platform, run headless, web-only and editor-only flows against a target with no DCV server or desktop environment, from a client with DCV Viewer not installed; assert zero password/provision/Viewer operations and verify an owned working transport. Repeat with concurrent capabilities. |
| AC-14 | Run current profile/codec/store tests with `swift test --package-path SSMConnectKit`; cross-import v1/v2 fixtures, change attached files externally, race Save, and verify identity, unknown fields, consent and original bytes on conflict. Check that a restricted Windows file and a Linux file with an ACL keep their permissions after a save, and that the staging files exclude other users. Verify refusal and original bytes for read-only files and links. With two helpers sharing a settings file, check that a settings save from the stale helper fails and preserves the profile saved by the other helper. |
| AC-15 | Controlled clock/expiry tests and native expiry/revocation scenarios: silent renewal, rejected refresh, one explicit login, pending-action resume, profile change, Stop and cancellation. Healthy established transports retain their target/auth context. |
| AC-16 | On macOS, run consent/setup/restore, policy and ownership refusal, and transport-loss scenarios with installed Chrome in Separate Browser mode and Zen in both modes. Report the versions used. Test that newer descriptor versions keep the same mode support. On Windows, run the applicable scenarios with installed Chrome in Separate Browser mode and check discovery after an automatic update. On Linux, run the applicable scenarios with the pinned Chrome version in Separate Browser mode. Confirm that Zen actions name the unavailable browser capability (#38). Selected private suffixes must fail closed while unrelated public browsing remains unchanged. |
| AC-17 | Native Remote-SSH scenarios cover concurrent windows, expired authorization/lease recovery, dirty buffers, app interruption and confirmed replacement. On Windows and Linux, start with VS Code closed, open a workspace through SSM Connect so it launches VS Code, create unsaved content, then kill the helper: VS Code keeps running with the unsaved content, its channels end, and editor recovery reconnects them through the replacement helper. Verify VS Code is outside the helper's job object or systemd unit. Reopen the original workspace authority and verify remote commands/editing without bypassing host-key checks. |
| AC-18 | On macOS, Disconnect leaves no plugin process or listening desktop port, and a normal Quit with the desktop, web forwards and the editor active leaves no plugin, ssh or SSM Connect editor proxy process and no listening tunnel port. macOS logout quits through the same `AppQuitHandler` shutdown, and macOS cancellation, sleep and that shutdown rest on tests added first failing (T81), built with a recording `WorkflowPlatform` rather than `WorkflowPlatform.macOS`: a private quit handler's shutdown with a connected desktop and active web forwards ends the plugin's and the ssh's processes; a profile change during a connect, the only way macOS cancels a desktop connect, ends the tunnel the connect started; Turn Off Web Forwards while they start ends the ssh; and a wake with a dead tunnel ends the original tunnel before the replacement starts, in the shared core and in the helper. The editor's controls rest on existing tests: Stop Remote Access on `EditorLeaseContinuationTests` ("LEASE-05: Stop, quit, profile/target/user change or revocation races renewal", whose stop case removes the lease file), Restore Editor Setup on `stopAll`, the path quit takes, which LEASE-05's quit case covers, plus `EditorWorkspaceRecoveryTests` ("UPGRADE-05: Restore Editor Setup clears every remembered resume intent"), and Cancel Recovery and Cancel Replacement Recovery on `EditorWorkspaceRecoveryTests` ("REBUILD-09 and UPGRADE-05: Cancel and Stop cannot recreate access during a readiness wait"); Cancel Forwarding Recovery takes the same `stop()` as Turn Off Web Forwards. On Windows and Linux, kill only the owned test client/process by PID during an active transport, start no replacement client, and check that every owned descendant (helper, plugin, SSH) ends while unrelated processes, and VS Code, DCV Viewer and browser windows SSM Connect launched, keep running. On Linux, also suspend the helper with SIGSTOP before killing the shell and verify that systemd ends the helper's unit and all its processes within 10 seconds; repeat disconnect/cancel, restart, sleep and logoff scenarios from a separate native test controller. On Windows and Linux, helper tests send `systemWake` with a connected desktop whose tunnel no longer answers (it reconnects) and with a healthy one (left alone), and shell tests raise a resume event (the WPF shell's PowerModeChanged with Resume, a fake logind's PrepareForSleep(false) for the Qt shell) and assert one `systemWake` command, each seen failing first. Helper tests with fake services also cover web forwards and the editor after a sleep: a web forwards SSH process that exits reconnects with a fresh key when Reconnect automatically is on and stops with an error when it is off, and a recovery request for an editor lease that expired starts editor recovery and ends with the editor active again. Natively, ubuntu-sandbox suspends with an RTC wake alarm with the desktop, web forwards and the editor connected; w11-sandbox's firmware offers no sleep state, so Windows sleep rests on these tests (owner decision, 2026-11-23). |
| AC-19 | Seed synthetic secrets, then inspect profiles, state/events, logs and temporary artifacts. Pass a synthetic StartSession token through desktop, tunnel-only and SSH launches. Check that the plugin receives the response in its environment and that child-process arguments omit the token. Exercise cross-user access, file substitution and stale owner and generation checks using native OS permissions. Report unexecuted native cases separately. |
| AC-20 | Run the complete current macOS package suite and build the release artifact on its native runner. Execute the current documented native flows against the baseline, without replacing an installed app unless separately authorized. |
| AC-21 | On Windows, from the signed-in user's session and over SSH, check that the MSI schedules RemoveExistingProducts after InstallFinalize and no custom action of the package between RegisterUser and InstallFinalize, and that the install guide asks a user whose upgrade is refused after a failed one to report it; fail an upgrade with a test build whose deferred custom action fails once its files are laid down and before it registers itself (just before RegisterUser), the installer log showing the failure after InstallFiles and the rollback after it; and cancel another at its Restart Manager prompt: each time the prior version stays installed and is the product the next upgrade replaces, `msiexec /x` of the new version then leaves no program folder, and Windows Installer lists no product of SSM Connect's upgrade code. Then upgrade a prior copy whose own removal fails only when an upgrade removes it: the new version is installed, registered and its helper starts, and the check reports whether the prior copy is still listed and what uninstalling leaves, the known limit Design states. On a clean target for each matrix entry, install the final package (Windows 11 x64: `winget install` from a locally validated manifest for the MSI; Fedora 43: `dnf install` of the `.rpm`; Ubuntu 24.04: `apt install` of the `.deb`), verify dependencies and launch, upgrade over the prior candidate, uninstall and check owned residue. Repeat the upgrade with the prior candidate running an active connection: on Windows, declining the Restart Manager prompt leaves the prior version installed and connected, and accepting closes it cleanly before install; on Linux, the running pair keeps its established connection; between builds whose bundled plugins differ, starting a new connection is refused with the "updated; restart it" message before any AWS call, and between builds that bundle a byte-identical plugin it proceeds on the running old helper; in both cases opening VS Code or requesting a new channel from an already open VS Code window is refused by the replaced proxy with that message before any AWS call, and killing the helper refuses its replacement launch. Repeat uninstall with an active connection: on Windows, declining leaves the client installed and connected and accepting closes it cleanly first; on Linux the running client keeps its established connection, a new connection or VS Code action shows the "removed; quit it" message without launching anything, a new channel from an open VS Code window fails with VS Code's SSH connection error and no AWS call, and after the user quits no program file or transient artifact (helper unit, lease, temporary file) remains while profiles, settings, browser profiles and routing and restore files are still present. Pause an `.rpm` and a `.deb` upgrade after only the helper executable is replaced: a new connection handled by the running old helper proceeds on the old build, a new channel from an open VS Code window proceeds on the old build, and killing the helper then refuses the replacement launch with the "updated; restart it" message. Repeat with only the plugin replaced: a new connection and a new VS Code channel are both refused with that message, and no launch whose files were replaced before its check starts files from two builds. Replace the helper between its check and its start and verify the handshake refuses it. Force a failed MSI upgrade and verify the previous version remains installed and runs with its state intact. For the `.rpm` and `.deb`, force a failure after at least one file has been replaced, reinstall the package with dnf or apt, and verify the client starts with its profiles and settings unchanged. Inspect both packages and verify every maintainer script action is non-fatal. Record exact OS/CPU/desktop and artifact hash. |
| AC-23 | Native Windows/Linux feasibility records must include exact Swift, AWS client commit and plugin versions, interactive SSO plus refresh, AWS response, usable SSM traffic, cancellation and owned-process cleanup. Later full native acceptance must use the final UI/core integration. |
| AC-24 | On PR #41's branch with the `release:preview` label, one run creates its prerelease without the latest mark and publishes every platform's assets. Rebuild through each actual release path; inspect the unpacked final artifact for selected core/helper/runtime assets, executable permissions or signatures as applicable, and licenses. Check that the WinGet manifest's SHA-256 matches the released MSI. Verify one platform's release does not require publishing another's. With the macOS job failed on request by a `fail_job=macos` dispatch at a labelled `[skip ci]` head, the Windows and Linux jobs still publish their assets to the release; Re-run failed jobs, whose second attempt does not fail on request, publishes the missing ZIP, and rerunning a platform job after its assets were published uploads nothing and leaves every published asset byte-identical, and Homebrew and WinGet installs still verify; platform jobs finishing at the same time leave one release holding every asset. A Windows/Linux-only release is not marked latest; a macOS ZIP uploaded to an older release after a newer one already has its ZIP leaves the newer release latest; the Homebrew sync then installs the latest macOS ZIP. |
| AC-25 | With fake ports recording every call, run each action with each required capability reported missing (Session Manager plugin for every action, OpenSSH and VS Code for editor actions, browser for managed browsing); assert the refusal names that capability and zero AWS calls, process launches and configuration writes were recorded. With DCV Viewer reported missing, a desktop connection keeps its tunnel up with the current warning, as `ConnectionStateMachineTests` requires today. Repeat natively on each matrix target with one capability removed, with every outbound connection from the client's process tree blocked and logged at the operating system (a network namespace whose only route is a logging proxy on Linux, an audited outbound firewall rule on Windows): no connection attempt is logged, no child process starts and no configuration file changes. On Linux, with Chrome installed at an unsupported version, the real browser discovery behind the helper's preflight refuses managed browsing naming the browser, and the only process started, recorded by the browser executable itself, is its `--version` probe. A positive control build that sends the direct STS identity request (`STSIdentityResolver`) before refusing must make this check fail. |
| AC-26 | In the owner's macOS account, with SSM Connect's preferences, Application Support folders, `~/.ssh/config` and the current app backed up first and restored afterwards (owner decision, 2026-11-24): the files copied back (`~/.ssh/config`, the app and the Application Support folders) byte-identical, and the preferences domain, restored with the app quit through `defaults import`, equal to the backup's `defaults export` key by key and value by value, both right after the import and after the restored current release is relaunched normally; the editor recovery intent and instance IDs, which a launch may rewrite, must decode to the same content, and the relaunch's AWS calls in the owner's account are expected (owner decisions after reviews R-40 and R-41). Use My Browser runs against a scratch Zen profile, never the owner's own (owner decision after review R-39). With representative profiles, attachments, editor recovery intent and integration metadata written by the current release: install the refactored build and verify identity, consent, restore and conflict behavior; then have it create or update state through every persisted-state writer: profiles, attachments, portable documents and settings (`ProfileStore`), editor recovery intent (`EditorRecoveryStore`), and browser routing and ownership records (`BrowserBootstrap`). Reinstall the current release and verify it reads each resulting artifact with the same identities, consent, conflict and restore behavior. |
| AC-27 | Helper protocol tests with fake ports: two concurrent commands each get one terminal result; a command conflicting with current state is refused before any recorded side effect; cancelling one workflow leaves a second running. Native tests on each Windows/Linux target: no named pipe or socket exists for the helper; a second launch focuses the first shell and starts no second helper; killing the shell ends the helper and all its descendants; killing only the helper during an established transport, with the shell running, ends every descendant before the replacement helper starts; killing the helper mid-StartSession fails that command with "core stopped", one replacement starts, and exactly one StartSession was recorded. A helper from a different build is refused at handshake. A replacement that exits at once, never completes its handshake, or stops answering heartbeats leads, within the stated limits, to "SSM Connect core unavailable" with Retry and no further automatic restart; a first helper that never handshakes leads there without any automatic restart; after ten healthy minutes one automatic restart is available again; a pending command whose cancel is not confirmed within 10 seconds leads to helper replacement. |
| AC-28 | Signing tests pass the published Signature Version 4 test suite on macOS, Linux and Windows. For each of the 11 SDK operations, fixtures recorded from the current SDK-based app through a local recording endpoint (requests, a success response, a throttling response and each service error the app translates) show the client sending equivalent requests to the same endpoint, retrying the same responses the same number of times, and producing the same typed error and message. Under a controlled clock, with no retry settings configured, the delays between attempts match the pinned SDK's retry strategy options; closed connections, HTTP timeouts and transient transport failures are retried as the SDK's retry classifier retries them; and cancelling during a backoff wait ends the call without another attempt; the existing error-translation tests pass on the client. Separately, without an endpoint override, the SDK's endpoint resolver and the client's give the same production endpoint for every service in standard, China and GovCloud regions. With `AWS_MAX_ATTEMPTS`, `AWS_RETRY_MODE`, `AWS_NEW_RETRIES_2026` or a shared-config retry setting present, the client's attempts and delays are unchanged; with `AWS_ENDPOINT_URL`, a service-specific endpoint variable or a shared-config endpoint present, every request still goes to the resolver's regional endpoint. The STS identity request makes exactly one attempt: a throttling, 5xx or access-denied response fails at once with the same typed error as today. Outside China, the STS identity request recorded from today's direct path matches the client's request byte for byte after signing with the same time; in China regions it goes to the resolver's `amazonaws.com.cn` host. Each of the 12 requests but GetSecretValue succeeds once against AWS natively on every matrix target; GetSecretValue rests on its recorded fixtures and client tests, as no single-user workstation resolves for a native run (owner decision, 2026-11-23). Inspecting every built artifact and the resolved package graph finds no aws-sdk-swift, aws-crt-swift or Smithy module. Fixtures recorded from the SDK show the clock-skew behavior: a signed request answered with `AuthFailure` or `RequestTimeTooSkewed` and a `Date` header 9 hours ahead is retried once, signed at local time plus that offset, and succeeds; a 4-minute difference is not corrected. Controlled-clock client tests check the offset is computed from the unadjusted local time and applied to later requests to that host only, the 300-second and 60-second thresholds, that a skew error with a near, missing or unparseable `Date` header clears a stored offset and retries once (a client whose local clock was repaired after an offset was learned recovers), a retry only when the stored value changed, that the retry counts as an attempt and waits its backoff, that a non-skew error with a far-off `Date` header is not treated as skew, and that two requests failing with the same skew at the same time yield one skew retry, as the SDK's store does. Retry-quota tests on one reused client check that 100 failed retries exhaust the 500 capacity so the next retryable failure is returned without a retry, that a timeout retry costs 10, that a success returns its retry's cost or 1, and that a clock-skew retry is refused when the quota is exhausted, matching recorded SDK behavior on a reused client. |
| AC-29 | The view-reading check fails for the removed clipboard auto-clear entry, for a recognized control added to a copy of a view without an inventory entry, and for a type on the scanner's unsupported list. It passes on the real views. `contracts/macos-parity.json` is then checked three ways: a Swift test that every listed helper command is in the command table, and Windows xUnit and Linux Qt drive-throughs that operate every listed control and assert its command frame and, where macOS asks, the confirmation shown first; in disconnected, connecting, connected and recovering states they assert each control's visibility and enabled state from the inventory and that an unavailable control sends nothing; and for each cancel-type control, with its workflow's command running, they assert one cancel frame for that command, its cancelled result after the resulting state, and an unrelated workflow left running. Helper command tests with fake services also cover the states that outlive a command: with a replacement waiting for review after Open VS Code finished, and with automatic editor recovery running with no command, Cancel Replacement Recovery and Cancel Recovery send `cancelEditorRecovery`, which leaves the editor workflow idle with no replacement or recovery pending, and web forwards and the desktop keep running; Cancel Forwarding Recovery does the same for web forwards. A shell test with the fake helper delays the result of a running Open VS Code until after the cancel frame and returns it as completed with a replacement pending: the shell sends `cancelEditorRecovery` once, the replacement clears, Open VS Code is not sent again, and the desktop workflow is untouched. Helper command tests with fake services cover each new command's macOS rules, including delete refused for the last profile, the active profile moving to the first remaining one, and the attached file left untouched. A native pass on w11-sandbox, Fedora 43 and Ubuntu 24.04 exercises each new control once against the owner's profile, except those that need a replaced workstation (the replacement and recovery controls), a single-user secret (Copy Password), keyboard input on Linux (typing into fields and changing pickers, which Qt interaction tests then type into and change, checking the saved values) or GNOME's portal file picker on Ubuntu, and Use My Browser's controls deferred to #38; those rest on the parity, helper and Qt interaction tests (owner decision, 2026-11-23). |
| AC-30 | Helper tests with an injected delay: the default window is 120 seconds, connect reports connected while the file still exists, the file is gone after the window, stdin EOF through `HelperExit` removes a waiting file before the 120-second timer, a connect through the helper's command removes a leftover file older than the window that a killed helper left, two connects 10 seconds apart leave the first file in place until its own deadline, and with the system clock moved five minutes forward between them the first file still stays until its deadline. A message test for the missing Viewer on Windows and on Linux, and the existing macOS launcher and message tests unchanged. Natively on ubuntu-sandbox, after logging the session out and back in so the Viewer starts cold, Connect opens the desktop with no copied file. |
| AC-31 | Check that `ci.yml` calls `vhco-pro/version-workflow` at a released commit with no `config-file-path`, that `gitversion.yml` is gone and that no workflow calls GitVersion or `gittools/actions` directly. A committed check, run by the release script tests, names AC-31's publishing jobs and fails unless the version job needs every other job, every publishing job needs the version job and runs only on its `tagged` output, no job outside the publishing set depends on the version job, and the `macos-package` check job runs on a macOS runner and runs `swift test --package-path SSMConnectKit` with no `--filter`; it fails on copies of `ci.yml` with one of those `needs` or the gate removed, with a non-publishing job added after the version job, with the macOS filter restored, and with the `macos-package` job on a non-macOS runner. On PR #41's branch, a run without the `release:preview` label pushes no tag; with the label one run tags a prerelease after its checks and its release names that tag; a later run at the same head tags and publishes nothing. |

## Tasks

Increment 1 builds the AWS client and proves it with the helper natively before
broad extraction, as Design requires. T1, T2 and T30 were dropped when performance
budgets moved to a follow-up feature (2026-11-23). T64, a fix for the T28
cancelled-upgrade finding, was dropped before it started on a first rerun that
did not reproduce it; the finding reproduces from the signed-in session, so T77
carries the fix. T65, the Ubuntu suspend, was dropped into the residual issue #40
by owner decision after implementation review R-44. T3 was dropped when
the SDK route proved blocked; its finding is in Context. T34 was split into
T37-T40, one per kind of parity evidence. Tasks that need live AWS, a native
host or an installed app run only under the owner's authority for that task.

The AWS client lives in its own Foundation-only package, `SSMConnectKit/AWSClient`, so its tests run on Linux and Windows before the extraction tasks make the main package portable; SwiftPM on Linux builds every test target of a package into one bundle, and `SSMConnectKitTests` imports AppKit.

- [x] T32 `SSMConnectKit/AWSClient/Package.swift`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/SigV4Tests.swift` - failing tests built from the published Signature Version 4 test suite and the existing STS presign cases; done: they fail because the signer does not exist (AC-28)
      Evidence: `swift test` in swift:6.4.2-noble (Linux x86-64) on SSMConnectKit/AWSClient, 2026-11-18: the build fails with `cannot find type 'SigV4' in scope` and `cannot find type 'AWSCredentialSet' in scope`, the stated reason. The 38 vectors are vendored from aws-c-auth cf69fb7 with its Apache-2.0 license.
- [x] T33 `SSMConnectKit/AWSClient/Sources/SSMConnectAWSClient/SigV4.swift` - the signer, used by the STS presign as well; done: T32 and the existing STS tests pass on macOS, Linux and Windows CI runners (AC-28)
      Evidence: `swift test` on SSMConnectKit/AWSClient passes all 4 tests (38 header and 38 query vectors, the STS known answer, suite presence) on Linux x86-64 (swift:6.4.2-noble, local), MacBook-Pro (macOS 26.6.2, Apple Swift 6.4, local) and the `aws-client` jobs of run https://github.com/vhco-pro/ssm-connect/actions/runs/44688246120 on windows-2025 (vs2026 image 20261116), ubuntu-24.04 and macos-15 at 6a94518; `swift test --package-path SSMConnectKit` on the Mac passes 298 tests in 36 suites with `STSPresigner` delegating to the signer. Windows needs `-D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH` because that image's MSVC STL requires Clang 22 and Swift 6.4.2 ships Clang 21; the vendored vectors needed `-text` to stay byte-exact on Windows checkouts.
- [x] T37 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/Fixtures/endpoints.json`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/EndpointParityTests.swift` - a recorder executable on the pinned aws-sdk-swift that writes each client's resolver output, without an override, for SSO OIDC, SSO, EC2, Systems Manager, Secrets Manager, EC2 Instance Connect and STS in standard, China and GovCloud regions, and failing tests that compare the client's resolver with it and check that endpoint settings in the environment and shared config change nothing; done: the tests fail because the client has no resolver (AC-28)
      Evidence: `FixtureRecorder endpoints` (aws-sdk-swift 1.7.62, built with `--build-system native` in swift:6.4.2 with libssl-dev, Linux x86-64) wrote 98 resolutions for 7 services and 14 regions, all https: China on `amazonaws.com.cn`, GovCloud and standard on `amazonaws.com`. `swift test` on SSMConnectKit/AWSClient then fails with `cannot find 'AWSEndpoints' in scope` and `cannot find type 'AWSService' in scope`, the stated reason, 2026-11-20.
- [x] T38 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/Fixtures/requests/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/RequestParityTests.swift` - record, through a local endpoint, the request each of the 11 SDK operations sends and the STS identity request from today's direct path, with a success response for each, and write failing tests that the client sends equivalent requests (the China STS host excepted) and decodes those responses to the same values; done: the tests fail because the client has no operations (AC-28)
      Evidence: `FixtureRecorder requests` (aws-sdk-swift 1.7.62, Linux x86-64) recorded 14 cases (four SSO OIDC, SSO GetRoleCredentials, four EC2, three SSM, Secrets Manager, EC2 Instance Connect) with the app's inputs; the STS case asserts the presigned GET URL STSPresignerTests pins today. Building the tests then fails with `cannot find type 'AWSClient'`, `'HTTPTransport'`, `'HTTPRequest'`, `'HTTPResponse'`, `'SSOToken'`, `'InstanceSummary'` and `'SessionStart'`, the stated reason, 2026-11-20 (checked in a copy without EndpointParityTests, whose missing resolver otherwise stops the build first).
- [x] T39 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/Fixtures/retries/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/RetryParityTests.swift` - record the SDK's attempts for throttling, 5xx, closed-connection, timeout and transient transport failures with nothing configured, derive its backoff bounds from the pinned retry strategy options, and write failing controlled-clock tests for attempt counts, delays, retry settings in the environment and shared config changing nothing, cancellation during backoff, and the STS request's single attempt; done: the tests fail because the client has no retry policy (AC-28)
      Evidence: `FixtureRecorder retries` (aws-sdk-swift 1.7.62, Linux, no AWS_* variables) recorded 14 scenarios: throttling, 500, 503, 408, RequestLimitExceeded, InternalError and a dropped connection retried, at most 3 attempts, first delays 0.18-0.99 s and second delays 1.17-1.64 s, within random()*2^n; a 5000 ms x-amz-retry-after ignored (0.19 s); AccessDenied, UnauthorizedOperation, SlowDown and AuthorizationPending not retried. The bounds come from smithy-swift 0.242.0 DefaultRetryStrategy, ExponentialBackoffStrategy (r = 2, max 20 s) and AWSRetryErrorInfoProvider. Building the tests then fails with `cannot find type 'AWSClient'`, `'HTTPTransport'`, `'HTTPRequest'` and `'HTTPResponse'`, the stated reason, 2026-11-20.
- [x] T40 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/Fixtures/errors/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/ErrorParityTests.swift` - on macOS, record the typed error and message the app's current translation produces for each service error the app translates, per operation, and write failing tests that the client's errors translate to the same; done: the tests fail because the client has no error results (AC-28)
      Evidence: the recorder lives in the main package as `SSMConnectKit/Tests/SSMConnectKitTests/Support/ErrorFixtureRecording.swift`, because the translation is internal to that macOS-only package; it runs only with SSM_ERROR_FIXTURES set and uses a stub SDK HTTP engine. On MacBook-Pro (macOS 26.6.2, Apple Swift 6.4) it recorded 27 errors across all six services, 2026-11-20: SSO OIDC errors carry no message, EC2 Instance Connect reports `Forbidden` and `EC2InstanceNotFound`, unmodeled errors arrive as UnknownAWSHTTPServiceError with type name, message and status. The full suite then passes 299 tests in 37 suites with the recorder skipped. ErrorParityTests fails to build with `cannot find type 'AWSClient'`, the stated reason.
- [x] T35 `SSMConnectKit/AWSClient/Sources/SSMConnectAWSClient/` - the client: REST JSON, EC2 Query, AWS Query and AWS JSON 1.1 encoding, endpoint resolution, the fixed retry policy and error results for the 12 requests, with `STSIdentityResolver` moved onto it; done: T37-T40 pass on macOS, Linux and Windows CI runners (AC-28)
      Evidence: `swift test` on SSMConnectKit/AWSClient passes 21 tests in 5 suites (98 endpoints and 98 configured-endpoint cases, 14 requests, 14 retry scenarios plus bounds, 27 errors, 76 SigV4 vectors, STS direct path, China host and single attempt, cancellation, transport classification) in swift:6.4.2-noble on Linux and in the `aws-client` jobs of https://github.com/vhco-pro/ssm-connect/actions/runs/44824516033 on windows-2025, ubuntu-24.04 and macos-15 at 86bfb71, 2026-11-20.
      Correction (R-24 F-01): the main package's `STSIdentityResolver` still sends through its own URLSession and `STSPresigner` keeps the hardcoded `amazonaws.com` host; only signing delegates to the client. Moving the production resolver is T46.
- [x] T41 `SSMConnectKit/AWSClient/Sources/SSMConnectAWSClient/HTTP.swift`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/TransportTests.swift` - share one process-wide ephemeral URLSession across transports, after the T5 helper crashed on Linux in FoundationNetworking (`_MultiHandle deallocated with non-zero retain count`) when per-client sessions were released mid-run; done: TransportTests fails first (`'session' is inaccessible`) and then passes with the full suite (AC-28)
      Evidence: `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble, 2026-11-21: the new test failed to build before the change and the suite passed 22 tests in 6 suites after it. A 200-iteration loop of short-lived default clients did not reproduce the crash on its own, so the test pins the design rather than the race; the live T5 runs after the change completed on Linux and Windows.
- [x] T42 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/Fixtures/skew/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/ClockSkewTests.swift` - record the SDK's response to skew errors with far-off and near `Date` headers (attempts, the retried request's signing time relative to local time, outcome), including a corrected client whose clock is then repaired and missing or invalid `Date` headers, and write failing controlled-clock tests for the per-host offset from unadjusted local time, both thresholds, clearing, retry only on a changed value, the retry counting as an attempt with backoff, non-skew errors ignored, and concurrent same-host failures yielding one skew retry; done: the tests fail because the client has no skew correction (AC-28)
  - Evidence: `FixtureRecorder skew` (aws-sdk-swift 1.7.62, native build backend) wrote 10 scenarios to `Fixtures/skew/`: far ahead and far behind `AuthFailure`, far `RequestExpired` and SSM `InvalidSignatureException` each retry once with the signing time moved by the server's offset; near (240 s), missing `Date` and a far `UnauthorizedOperation` make one attempt and fail; a learned offset is reused on the next call and cleared then retried once the clock is repaired; two concurrent failing calls make three attempts, one success and one error. With a temporary no-op `ClockSkewStore` (not committed) so the suite compiles, `swift test --filter ClockSkew` in `swift:6.4.2-noble` failed 25 issues across 7 of 8 tests: every skew scenario stops after its first `AuthFailure` ("Caught error: m (AuthFailure, HTTP 401)", attempt count 1 against the SDK's 2 to 4), because the client has no skew correction. The near, missing-`Date`, non-skew and 290 s cases already pass, as they assert no retry.
- [x] T45 `SSMConnectKit/Tools/FixtureRecorder/`, `SSMConnectKit/AWSClient/Tests/SSMConnectAWSClientTests/RetryQuotaTests.swift` - record the SDK's retry quota on one reused client (exhaustion after repeated failed retries, timeout cost, replenishment on success) and write failing quota tests, including a skew retry refused when exhausted; done: the tests fail because the client has no retry quota (AC-28)
  - Evidence: `FixtureRecorder quota` (aws-sdk-swift 1.7.62, stub HTTP engine, one reused EC2 client per scenario) wrote 5 scenarios to `Fixtures/quota/`: 50 calls failing with HTTP 500 make 3 attempts each and the 51st makes 1; 25 timing-out calls (`URLError.timedOut`) spend the same quota; 50 lost-connection calls cost the ordinary 5 per retry; after exhaustion 5 successes allow exactly one retry, a success after it refunds that retry, and the next failing call makes 2 attempts; a far `AuthFailure` after exhaustion makes 1 attempt. With the temporary no-op `ClockSkewStore` (not committed), `swift test --filter RetryQuota` in `swift:6.4.2-noble` failed the exhausted, timeout, lost-connection and refill scenarios and the per-client test ("Expectation failed: attempts == step.attempts"): calls keep retrying after the quota is spent, because the client has no retry quota. The skew-refused scenario passes for now only because the client makes no skew retry yet; it constrains T43's skew retry.
- [x] T43 `SSMConnectKit/AWSClient/Sources/SSMConnectAWSClient/` - the process-wide clock-skew store with atomic per-host updates, the signing offset and the corrected retry, and the per-client retry quota; done: T42, T45 and the rest of the client suite pass on macOS, Linux and Windows CI runners (AC-28)
  - Evidence: at 4d200df, `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble passed 33 tests in 8 suites, the T42 skew parity and controlled-clock tests and the T45 quota tests included; the helper spike still built against it. GitHub Actions run 44898603627 (Swift portability spikes, push of 4d200df) passed the `aws-client` job on ubuntu-24.04, macos-15 and windows-2025. The same run's two Windows `portability` jobs failed compiling aws-crt-swift (`aws_test_harness.h`: undeclared `EXCEPTION_EXECUTE_HANDLER`, `GetConsoleMode`), as they did in run 44887308300 before this change: that spike builds the SDK itself on Windows, which this client replaces.
- [x] T44 `spikes/helper-feasibility/Sources/HelperSpike/main.swift`, `spikes/helper-feasibility/drive.py` - a `cancel` command that ends the action in progress (device-code polling or tunnel start) while further commands are read, and a tunnel check that sends a TLS ClientHello through the forwarded port and receives the workstation's ServerHello; done: rerunning T5 on Windows 11 and Fedora 43 records a ServerHello received through the tunnel and a cancelled sign-in poll and tunnel start, each reporting cancellation with no plugin left running (AC-23)
  - Evidence: 2026-11-21, `drive.py` against the owner's Identity Center profile on Fedora 43 x86-64 (11:30 UTC) and Windows 11 Pro 10.0.26300 x64 (11:40 UTC), same results on both. A first sign-in was started and cancelled while it polled: `cancelling`, then `cancelled` with no plugin running, and its code was never approved. After a tunnel opened, a TLS handshake through the forwarded port completed: ServerHello received, TLSv1.3 TLS_AES_256_GCM_SHA384, the workstation certificate with the same SHA-256 fingerprint on both platforms. A tunnel start cancelled right after its plugin started reported `cancelled` with no plugin running, and the driver found that plugin process gone. The first Fedora run exposed a hang on `quit`: `exit()` waited for the stdio lock that the stdin thread held in `readLine()`, so the driver timed out after `bye`; the helper now reads standard input through `FileHandle`, and with stdin still open it exits 0 straight after `bye`. Transcripts are kept outside the repository because they carry the owner's account identifiers.
- [x] T4 `spikes/helper-feasibility/` - a feasibility harness on the T35 AWS client and three reused portable types (`SSMSessionResponse`, `AWSRegion`, `IdentityMapper`), with its own SSO and plugin orchestration, speaking over stdin/stdout; it is subset evidence, not the final workflow integration; done: it builds natively on Windows 11 x64 and Fedora 43 x86-64 (AC-23, AC-28)
      Evidence: 2026-11-21. Windows 11 Pro 10.0.26300 x64 (w11-sandbox; Swift 6.4.3, Build Tools 2022 17.14 with MSVC 14.44, installed by PDS `Install-SwiftToolchain`, https://github.com/michielvha/PDS/pull/61): `run.ps1` built HelperSpike.exe natively, and it answered ready, an unknown command, `identity` before sign-in (`notSignedIn`) and `quit`. Fedora 43 x86-64: `run.sh` built it with `--static-swift-stdlib` in swift:6.4.2-noble on the Fedora host, and the binary ran natively on Fedora 43 (linking Fedora's libcurl and libxml2) with the same answers. The Linux build used the official container rather than a Fedora-packaged toolchain. Live AWS behaviour is T5.
- [x] T5 `docs/specs/cross-platform-client.spec.md` - run T4 on Windows 11 x64 and Fedora 43 and record exact Swift, AWS client commit and plugin versions, interactive SSO and refresh, an AWS response, usable SSM traffic, cancellation and owned-process cleanup as an annotation under this task; done: every item is recorded as observed (AC-23)
      Evidence: `spikes/helper-feasibility/drive.py` against the owner's Identity Center profile, 2026-11-21, the second device code of each run approved through auth-refresh's admin lane. Versions: AWS client at 4d200df (clock-skew correction and retry quota included), helper at 4f5bb88; Swift 6.4.2 for the Linux build (official container, `--static-swift-stdlib`, run natively on the Fedora host) and Swift 6.4.3 on Windows (native build, VS Build Tools 2022, MSVC 14.44); Session Manager plugin 1.2.814.0, AWS's published builds, hashed. Fedora 43 x86-64 at 11:30 UTC and Windows 11 Pro 10.0.26300 x64 at 11:40 UTC, same results: a sign-in poll cancelled with `cancelled` and no plugin; interactive SSO device authorization returned a token with a refresh token, then role credentials; STS identity resolved and mapped to the Linux username; DescribeInstances found the workstation by tag, running; StartSession plus the plugin opened a port forward within a second, and a TLS 1.3 handshake with the workstation completed through it (ServerHello received, the same certificate fingerprint on both platforms), which is SSM traffic reaching the workstation; the SSO token refresh returned new credentials; `stop` ended the plugin; a tunnel start cancelled after its plugin started left no plugin running; after `quit` with a tunnel open the plugin was gone and the helper exited 0. The earlier runs of this task found and fixed per-client URLSessions crashing on Linux (T41), an HTTP readiness probe (now a TCP connect), stdout writes trapping on a closed pipe on Windows, the missing clock-skew correction (T42, T43) and a hang on quit (T44). Not covered: the final workflow integration and packaged shells, which are later tasks; this is subset evidence.
- [x] T6 `scripts/check-boundaries.sh` - check that SSMConnectDomain and SSMConnectWorkflow sources import none of AppKit, SwiftUI, Darwin, ServiceManagement, UserNotifications or an AWS SDK module; done: it fails because those targets do not exist yet (AC-11)
  - Evidence: `scripts/check-boundaries.sh` exits 1 with "target SSMConnectDomain does not exist" and the same for SSMConnectWorkflow. Against a scratch tree it passed a Domain file importing Foundation and SSMConnectAWSClient (with `import AppKit` only in a comment) and flagged a Workflow file's `@preconcurrency import struct AppKit.NSImage`, `import Darwin` inside `#if canImport(Darwin)`, `@_spi(X) import AWSSSO` and `import SmithyHTTPAPI`, while leaving `import SwiftUIExtras` alone.
- [x] T7 `SSMConnectKit/Package.swift`, `SSMConnectKit/Sources/SSMConnectDomain/` - move models, validation, the profile codec and typed errors, re-exported by the umbrella; done: `swift test --package-path SSMConnectKit` and the Xcode app build pass, and T6 passes for Domain (AC-11, AC-20)
  - Evidence: 2026-11-21. SSMConnectDomain holds the former `Models/` files plus `AWSConfigParser`, `IdentityMapper`, `SSOToken`, `ProfileEditorValidation` and `ProfileDocumentCodec` (depending only on Yams), and the remote-folder rule as `RemoteFolder`, which `RemoteSSHConfiguration.folderURI` now calls with the same error. The umbrella re-exports the target (`Exports.swift`). Declarations that were internal are `package`, with explicit `package` memberwise initializers matching the synthesized ones, so nothing new became public. The target builds alone on Linux (swift:6.4.2-noble). `scripts/check-boundaries.sh` reports SSMConnectDomain ok, and still fails for the missing SSMConnectWorkflow. On MacBook-Pro (macOS 26.6.2), from a copy of the tree in /tmp: `swift test --package-path SSMConnectKit` passed 302 tests in 37 suites, and `scripts/release.sh` (XcodeGen 2.48.0 run from /tmp) built and verified the ad-hoc signed Release app and packaged it. The helper and portability spikes copy their files from the new paths and still build; the portability spike's `swiftc` call passes `-package-name`, and the portability workflow's path filter follows the move.
- [x] T8 `SSMConnectKit/Sources/SSMConnectWorkflow/` - move the connection, authorization and remote-development state machines and their retry and cancellation rules onto injected ports, moving Darwin signal handling and browser opening into macOS adapters; done: package tests pass and T6 passes (AC-11, AC-15, AC-20)
  - Evidence: 2026-11-21. SSMConnectWorkflow holds the connection, authorization, remote-development and web-forwards state machines, their service, tunnel, DCV, readiness, clipboard, notification and key-value ports with the mocks, the connection log, editor recovery, the SSH setup, lease and key types, private-file writes and the app launch and quit hooks. Each state machine's designated initializer takes a `WorkflowPlatform`: ending a child process at quit (the SIGTERM, 0.3 s, SIGKILL sequence), the SDK error text, the rejected-authorization, permission-denied and expired-credential checks, STS username and token, and `OwnerOnlyFiles` (owner and permission checks and the `fcntl` publication lock). The umbrella supplies `WorkflowPlatform.macOS` and keeps every previous initializer as a convenience initializer with the same defaults, so the app shell and tests construct the machines unchanged. The macOS pieces stay in the umbrella: `os.Logger` mirroring (`ConnectionLog.unified()`), `UNUserNotificationCenter`, the `NWConnection` and HTTPS readiness probes, the state colours, the Carbon launch check, NSPasteboard, the editor CLI preflight and the lease owner's `NSRunningApplication` check. The target builds alone on Linux (swift:6.4.2-noble), and `scripts/check-boundaries.sh` reports both SSMConnectDomain and SSMConnectWorkflow ok. On MacBook-Pro (macOS 26.6.2), from a copy of the tree in /tmp: `swift test --package-path SSMConnectKit` passed 302 tests in 37 suites, and `scripts/release.sh` built and verified the Release app. The one C call left in the shared targets is `rename` for atomic private writes, which Windows provides with different overwrite rules; the Windows adapters (T17) decide how private files are written there.
- [x] T9 `SSMConnectKit/Sources/SSMConnectAWS/` - move the AWS boundary into its own target: the T35 client for Linux and Windows, and the existing SDK adapters for macOS until T36, with STS presigning and error translation shared; done: package tests pass on macOS and the T37-T40 parity tests pass on Linux and Windows (AC-11, AC-28)
  - Evidence: 2026-11-21. SSMConnectAWS holds the AWS boundary. On every platform: the service ports on SSM Connect's client (`ClientEC2Service`, `ClientSSMService`, `ClientSecretsService`, `ClientInstanceConnectService`, each making one client per call as the SDK services do), the STS presigner and identity resolver, and the shared error rendering `AWSErrorText`, which the SDK path's `ConnectionStateMachine.message(from:httpStatus:)` now also uses. On macOS only (`#if os(macOS)`, with the aws-sdk-swift products conditioned on macOS): the existing SDK services, the SSO provider and token cache, and `SDKErrorText`, still the macOS defaults until T36. The target builds on Linux with the client path alone (swift:6.4.2-noble). On MacBook-Pro, from a copy of the tree in /tmp, `swift test --package-path SSMConnectKit` passed 310 tests in 38 suites, including `ClientServicesTests`: tag resolution with the SDK service's no-match and several-match errors, state mapping, polling to running and terminated, port-forward session parameters, waiting for PingStatus Online, missing and empty secrets, a refused or failed key push, and the error rendering. The T37-T40 parity suites are in the unchanged AWS client package and passed on ubuntu-24.04, windows-2025 and macos-15 in run 44898603627. Not yet on the client: the SSO sign-in provider, which reads the SSO cache with CryptoKit and stays SDK-based on macOS; the Windows and Linux helper composition (T15) is where it gets a client implementation.
- [x] T10 `SSMConnectKit/Sources/SSMConnectMacOS/`, `SSMConnectKit/Sources/SSMConnectUI/` - move AppKit adapters, persistence, DCV, browser and editor launchers and SwiftUI, keeping the composition root in the umbrella; done: the complete package suite passes and `scripts/release.sh` builds the app on a native macOS runner (AC-20, AC-24)
  - Evidence: 2026-11-21. SSMConnectMacOS holds the macOS adapters: the app delegate, DCV launching and viewer settings, the `NWConnection` and HTTPS readiness probes, unified logging, browser bootstrap and Firefox proxy setup, the login item, NSPasteboard, profile file IO and the profile store, notifications, the bundled plugin and SSH tunnels with the plugin process, the editor preflight, the remote SSH bridge, and `OwnerOnlyFiles.posix`. SSMConnectUI holds the SwiftUI views and the state colours. The umbrella keeps only the composition root (`MacOSWorkflow.swift`: `WorkflowPlatform.macOS` and the state machines' macOS initializers), the re-exports and the notices resource. On MacBook-Pro (macOS 26.6.2), from a copy of the tree in /tmp: `swift test --package-path SSMConnectKit` passed 310 tests in 38 suites, and `scripts/release.sh` (XcodeGen 2.48.0 from /tmp) built, signature-verified and packaged the ad-hoc signed Release app. `scripts/check-boundaries.sh` still reports both shared targets ok. That Mac is the native macOS host used here; the hosted macos-26 release job runs the same script on the next release from `main`.
- [x] T11 `SSMConnectKit/Tests/SSMConnectKitTests/Services/PersistedStateCompatibilityTests.swift` - fixtures written by the current release are read, and written back by every writer (`ProfileStore`, `EditorRecoveryStore`, `BrowserBootstrap` records) in the current-release keys and versions; done: the tests pass (AC-26, AC-14)
  - Evidence: 2026-11-21. `Tools/PersistedStateRecorder/PersistedStateRecorder.swift`, run inside a v0.7.1 checkout on MacBook-Pro, used the release's own `ProfileStore`, `EditorRecoveryStore` and `BrowserBootstrap` to write two profiles (multi-user desktop; tunnel-only with web forwards, a local forward, Zen Separate Browser and remote development), the active profile, non-default settings, an editor recovery intent, and a Separate Browser launch. It produced `Fixtures/persisted-state/`: all six `ssmconnect.*.v1` keys, the routing record and `user.js`. `PersistedStateCompatibilityTests` read them with the refactored code: every key present; the profiles, active profile, settings and nested configuration decoded; the editor intent read; `ProfileStore` and `EditorRecoveryStore` writing the same keys back with the same JSON content and version 1; `BrowserBootstrap` writing the same routing record and preferences for the same profile (paths compared relative to the browser root), and the release's routing record decoding and re-encoding unchanged. `swift test --package-path SSMConnectKit` passed 315 tests in 39 suites. Not recorded: the running-browser instance record, which only the real NSWorkspace launch path writes; its private type and encoding are unchanged from v0.7.1 apart from access modifiers.
- [x] T12 `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/CapabilityPreflightTests.swift` - failing tests: each missing hard requirement refuses with its name and no recorded AWS call, process launch or configuration write; a missing DCV Viewer keeps the tunnel with the current warning; done: they fail because preflight does not exist (AC-25)
  - Evidence: 2026-11-21. `CapabilityPreflightTests` with recording fakes. A missing plugin refuses dcvViewer and tunnel-only connections with no sign-in, EC2, SSM, tunnel, DCV or instance-ID write. A missing plugin or OpenSSH refuses web forwards with no sign-in, session, key, key push, SSH or PAC write. A missing browser refuses managed browsing before connecting or launching. A missing plugin, OpenSSH or VS Code refuses the editor with no sign-in, editor CLI preflight, launch or lease write and no new file under its root (VS Code keeps the current `RemoteSSHError.unavailable` message). A missing DCV Viewer keeps the desktop tunnel connected with the current warning. The web-forwards test doubles gained a reported-missing capability and a preflight error. On MacBook-Pro, `swift test --package-path SSMConnectKit --filter CapabilityPreflight` failed to build: "cannot find 'CapabilityError' in scope", "cannot find type 'Capability' in scope" and "extra argument 'sshAvailable' in call", because preflight does not exist.
- [x] T13 `SSMConnectKit/Sources/SSMConnectWorkflow/CapabilityPreflight.swift` - preflight before any effect; done: T12 and `ConnectionStateMachineTests` pass (AC-25, AC-13)
  - Evidence: 2026-11-21. `CapabilityPreflight.swift` defines the four capabilities and their refusal messages. The connection workflow refuses a missing plugin (the tunnel provider's existing availability check, now run first) before region checks and sign-in. Web forwards ask the SSH tunnel port's new `unavailableCapabilities()` (plugin and `/usr/bin/ssh` on macOS) before sign-in. The editor checks its plugin path and a new `sshAvailable` port before sign-in, the editor CLI or a lease write, keeping VS Code's existing message. Managed browsing keeps the browser preflight that already ran before connecting. Three existing editor tests that had no plugin path now pass one, because the plugin is required for every action. On MacBook-Pro, `swift test --package-path SSMConnectKit` passed 320 tests in 40 suites, `CapabilityPreflightTests` and `ConnectionStateMachineTests` included. SSMConnectWorkflow still builds alone on Linux, and the boundary check passes.
- [x] T14 `SSMConnectKit/Tests/SSMConnectHelperTests/ProtocolTests.swift` - failing protocol tests with fake ports: framing, refusal of a different build at handshake, one terminal result per admitted command, refusal before side effects, cooperative cancel isolation, heartbeat; done: they fail because the helper targets do not exist (AC-27)
  - Evidence: 2026-11-21. `ProtocolTests` with fake ports covers: newline-delimited JSON frames split across reads with CRLF tolerated, a 1 MiB limit and malformed frames; every frame type round-tripping; a different build refused at handshake with nothing admitted afterwards; a command before the handshake rejected; two concurrent commands each getting exactly one terminal result; a command whose admission check fails, a busy workflow, an unknown command and a reused ID all rejected with no side effect; cancelling one workflow leaving another running to completion; a failure as one failed result with its typed error; heartbeats answered while a command runs; ordered events; shutdown cancelling in-flight commands with one terminal result each. Two executable tests check that the helper reports its build, writes only frames to stdout, diagnoses a malformed frame on stderr and exits 0 on stdin EOF, and exits non-zero after refusing another build. The manifest gained the `SSMConnectHelperTests` target. `swift build --target SSMConnectHelperTests` in swift:6.4.2-noble failed: "product 'SSMConnectHelperProtocol' required by package 'kit' target 'SSMConnectHelperTests' not found", because the helper targets do not exist.
- [x] T15 `SSMConnectKit/Sources/SSMConnectHelperProtocol/`, `SSMConnectKit/Sources/SSMConnectHelper/` - helper executable over stdin/stdout with diagnostics on stderr, exiting on stdin EOF; done: T14 passes on macOS, Ubuntu and Windows CI runners (AC-27, AC-11)
  - Evidence: 2026-11-21. SSMConnectHelperProtocol (frames, codec, reader, `HelperSession`) and the SSMConnectHelper executable (`--build`, frames on stdout through FileHandle, diagnostics on stderr, stdin read on its own thread, exit 0 on EOF and 1 after refusing a handshake). The manifest declares the macOS adapters, SwiftUI, the umbrella, the proxy and aws-sdk-swift only when evaluated on macOS, so the shared layers and the helper build and test on Linux and Windows. GitHub Actions run 44934635180 (push of 04d17af): the new `helper` job ran `swift test --package-path SSMConnectKit --filter SSMConnectHelperTests` and passed on ubuntu-24.04, windows-2025 and macos-15. The 14 tests also passed in swift:6.4.2-noble, natively on w11-sandbox (Windows 11, Swift 6.4.3), and on MacBook-Pro alongside the 320-test package suite. The same run's Ubuntu portability spike failed when swiftbuild itself crashed (SIGSEGV in its `Process.run` while building the aws-sdk-swift probe from the unchanged pins), and its two Windows portability jobs failed as before on aws-crt-swift. The helper registers no commands yet; the shells' workflows add them.
- [x] T16 `SSMConnectKit/Sources/SSMConnectWorkflow/LeaseOwner.swift`, `SSMConnectKit/Sources/SSMConnectProxy/` - lease owner identity behind a port (the app process on macOS, the helper's PID and start time on Windows and Linux), so the proxy ends channels when the owner is gone, and record the owner's build in the lease so a proxy of a different installed build refuses new channels before any AWS call; done: new lease tests pass on all three platforms and existing Remote-SSH tests pass unchanged (AC-17)
  - Evidence: 2026-11-21. `LeaseOwner.swift` adds `InstalledBuild`, `LeaseOwnerIdentity`, the `LeaseOwnerProbing` port and, for Windows and Linux, `ProcessLeaseOwner`: the helper's PID with its kernel start time (`GetProcessTimes`; field 22 of `/proc/<pid>/stat`), so a finished or reused PID is not active. On macOS, `ApplicationLeaseOwner` wraps the existing NSRunningApplication check, which the proxy and the editor's default owner closures now use. Leases record `ownerBuild` (optional, omitted when nil so earlier leases still decode), renewal keeps it, and continuation requires it unchanged. The editor proxy calls `requireSameBuild()` right after validating the lease and before any AWS call, refusing with "SSM Connect was updated; restart it." (`RemoteSSHError.updated`). The proxy executable target is unchanged; its runtime lives in SSMConnectMacOS. The new `SSMConnectWorkflowTests` target (`LeaseOwnerTests`) passed in swift:6.4.2-noble (5 tests with the process owner), natively on w11-sandbox (Windows 11, 5 tests) and on MacBook-Pro (4 tests; the process owner is Windows and Linux only). The full macOS suite passed 320 tests in 40 suites, with no existing Remote-SSH test file changed. The CI `helper` job now runs these tests too.
- [x] T17 `SSMConnectKit/Sources/SSMConnectWindows/` - core-side Windows adapters: per-user ACL atomic files, key-value store, plugin and SSH process launch, VS Code, Chrome and Zen discovery with per-platform pinned versions; done: adapter tests pass on the windows-2025 runner (AC-19, AC-16, AC-17)
  - Evidence: 2026-11-21. SSMConnectWindows, declared only when the manifest is evaluated on Windows, holds:
    - `WindowsPrivateFiles`: owner-only directories and files created with a protected DACL whose single ACE grants the current user, written to a temporary sibling and replaced with `MoveFileExW`, refusing junctions and symbolic links; an owner-only check (owner is the current user, no allow ACE for another SID); an unshared lock handle; and `OwnerOnlyFiles.windows`.
    - `WindowsKeyValueStore`: an owner-only JSON file under `%LOCALAPPDATA%\SSM Connect`.
    - `WindowsTools`: the bundled plugin beside the helper, `%SystemRoot%\System32\OpenSSH`, and per-user or machine VS Code, reporting missing capabilities; `WindowsProcessLauncher` with the plugin command line now shared as `PluginArguments` in SSMConnectWorkflow, which the macOS tunnel also calls.
    - `WindowsBrowserDiscovery`: Chrome (versioned folder holding chrome.dll) and Zen (application.ini). A browser is offered only at a version in `pinnedVersions`, which stays empty until the Windows acceptance run records the versions that passed, and Chrome only in Separate Browser.

    The owner-only port now receives the file URL, which Windows needs to read the ACL. Found on the way: Win32 calls need the native path form, not Foundation's "/C:/...". `SSMConnectWindowsTests` (8 tests: private files and replacement, a widened ACL, a junction, the lock, the key-value store, tool discovery, process launch, browser discovery and pinning) passed natively on w11-sandbox and in GitHub Actions run 44937686805 on windows-2025, whose test step succeeded; that job is marked failed only by the checkout action's post-job cleanup while it terminated orphaned git processes. The macOS (320) and Linux (19) suites still pass.
- [x] T18 `windows/tests/SSMConnect.App.Tests/HelperHostTests.cs` - failing tests for the helper host: a job object per helper, terminate and wait empty before a replacement, one automatic restart under the handshake, heartbeat and cancel limits with its re-arm, the error with Retry, single instance, user apps started outside the job, and the "updated; restart it" message on a build mismatch; done: they fail because the host does not exist (AC-18, AC-27, AC-21)
  - Evidence: 2026-11-21. `HelperHostTests` (xUnit v3, `FakeTimeProvider`) uses an in-process fake helper that speaks the real line protocol over anonymous pipes, plus real job objects with cmd.exe children. It covers: handshake and one terminal result; a build mismatch showing "SSM Connect was updated; restart it." with no replacement; a first helper that never handshakes leading to "SSM Connect core unavailable" without a restart; one automatic restart that terminates and empties the old job before starting the next, then Retry; ten healthy minutes re-arming the restart; a missed heartbeat counting as stopped; an in-flight command failing with "core stopped" and never resent; a confirmed cancel; an unconfirmed cancel replacing the helper after 10 s; each helper and its descendants in a kill-on-close job, empty after terminate; user apps started outside the job; and a second launch signalling the first. The scaffolding is new: `windows/Directory.Build.props` (from ce24cf2), `SSMConnect.slnx`, `nuget.config` and a minimal WPF `SSMConnect.App` project. On w11-sandbox (.NET SDK 10.0.404, installed by PDS `Install-DotnetSdk`), `dotnet test windows\SSMConnect.slnx` failed to compile: "The type or namespace name 'Helper' does not exist in the namespace 'SSMConnect.App'" and "'HelperHost' could not be found", because the host does not exist.
- [x] T19 `windows/src/SSMConnect.App/HelperHost.cs` - the helper host; done: T18 passes (AC-18, AC-27)
  - Evidence: 2026-11-21. `Helper/HelperHost.cs`:
    - The handshake limit starts before `hello` is written.
    - Heartbeats run on the injected `TimeProvider`, and an unanswered one counts as a stop. A cancel unconfirmed within its limit counts as a stop too.
    - Each helper stops once. Its in-flight commands fail with "core stopped" and are never resent, and its container is terminated and empty before anything else happens.
    - Only a helper that completed its handshake earns the single automatic replacement, which is re-armed after ten healthy minutes or by Retry. Otherwise the host shows "SSM Connect core unavailable".
    - A `differentBuild` refusal shows "SSM Connect was updated; restart it."
    - An exit counts once the reader has drained stdout, or after a second when a descendant holds the pipe open.

    Beside it: `JobObject` (kill-on-close; assign, contains, active count, terminate and wait empty), `JobHelperSpawner` (the bundled helper on anonymous pipes in a new job, stderr to the log), `UserApplications` (started from the shell's process, outside every job) and `SingleInstance` (a session mutex, with a second launch signalling the first). Found on the way: an exit notice could resolve the handshake before the `refused` frame was read, and two tests advanced the fake clock ahead of the host. On w11-sandbox (.NET SDK 10.0.404), `dotnet test windows\SSMConnect.slnx` passed all 12 `HelperHostTests` in three consecutive runs.
- [x] T47 `SSMConnectKit/Sources/SSMConnectAWS/`, `SSMConnectKit/Tests/SSMConnectAWSTests/` - SSO sign-in, silent refresh and role credentials on SSM Connect's client for Windows and Linux, with the same `~/.aws/sso/cache` file names and contents and the same refresh and rejection rules as `AWSAuthProvider` on macOS; done: tests with a scripted transport pass on macOS, Linux and Windows, and for the same start URL write the cache file `AWSAuthProvider` writes (AC-15, AC-28)
  - Evidence: 2026-11-21. `ClientAuthProvider` (SSMConnectAWS, every platform) applies `AWSAuthProvider`'s steps on SSM Connect's client: cache reuse outside the renewal lead time, silent refresh written back with a rejected refresh falling back to sign-in, and the device authorization grant (open the URL, wait while pending, five seconds more on slow_down, InvalidGrant rechecking the cache). It also matches role credentials from epoch milliseconds, "not assigned this role" on 403 or ForbiddenException, and the same rejected-authorization and permission type names. `SSOCacheReader` is now portable (swift-crypto SHA-1, the version the AWS client pins), so both providers write the same AWS CLI cache file. The new portable `SSMConnectAWSTests` (`ClientAuthProviderTests`, 7 tests, scripted SSO endpoints) check reuse with no OIDC call, refresh into the same file, fallback after a rejected refresh, the device grant with its URL, waits and cache keys, the file named by the start URL's SHA-1 (`aa477ced...json`, computed independently), sign-in required, role access denied, and the error rules. They passed in swift:6.4.2-noble, on w11-sandbox and on MacBook-Pro, where the 320-test package suite, with the SDK provider's cache tests, also passed. The CI `helper` job runs them too.
- [x] T48 `SSMConnectKit/Sources/SSMConnectHelper/`, `SSMConnectKit/Tests/SSMConnectHelperTests/` - the helper's command table: compose the workflows with the SSMConnectAWS client services, the T47 provider and the Windows adapters (T22 adds Linux), map each shell action (sign in, connect, disconnect, stop workstation, open the editor, start and stop web forwards, open the managed browser, import and save profiles) to its workflow, stream workflow state as ordered events, and ask the shell to start VS Code, DCV Viewer and browsers through an event; done: helper tests with fake services drive every command to its terminal result and event sequence on macOS, Linux and Windows (AC-11, AC-12, AC-13, AC-15, AC-27)
  - Evidence: 2026-11-21.
    - **Runtime:** a new library target, SSMConnectHelperCore, so tests import it on every platform including Windows; the executable stays a thin `main.swift`. `HelperRuntime` composes the shared profile store, authorization session and the desktop, web-forwards and editor workflows from `HelperServices`, and its table maps each shell action to one workflow, with admission checks (configured profile, connected, editor or web forwards on) before any effect, workflow state streamed as ordered events, and cancel tearing the workflow down. `ShellRequests` sends the sign-in URL, launches of DCV Viewer (a written connection file), VS Code (the workflow's arguments) and the managed browser, clipboard text and notifications to the shell as events.
    - **Moved to SSMConnectWorkflow:** `ProfileStore` behind a new `ProfileFileAccessing` port (macOS keeps POSIX `ProfileFileIO`; Windows and Linux get `PortableProfileFiles`); the SSH command line as `SSHArguments` (POSIX and Windows quoting); `WebForwardsPAC`; and the Windows ACL private-file writer, so `BrowserPrivateFiles` is owner-only on Windows too and no longer hits `rename`'s refusal to replace there, which made the editor fail with CocoaError 512.
    - **Windows composition:** client services and `ClientAuthProvider`, a process tunnel with TCP readiness, the OpenSSH tunnel, ssh-keygen, a TLS ClientHello readiness probe (the plugin accepts locally before the workstation listens), Windows private files, the key-value store and browser discovery.

    `HelperCommandTests` (10 tests, fake services) drives every command to its terminal result and event sequence: profiles saved, listed, activated, imported and an unknown ID failed; connect refused while unconfigured, then streamed to connected with a DCV Viewer launch request; stop refused while disconnected, then stopped; cancelled connect; sign-in; editor setup and open with a VS Code launch request; web forwards on and off; the managed browser opened, or refused by name when unsupported; and the full command set. They passed in swift:6.4.2-noble (36 tests in 4 suites), natively on w11-sandbox (24 helper tests with the Windows composition compiled), and on MacBook-Pro with the 320-test package suite. Not yet working on Windows: the editor's SSH proxy, which is still a macOS-only executable. Linux joins with T22.
- [x] T49 `SSMConnectKit/Sources/SSMConnectProxy/`, `SSMConnectKit/Sources/SSMConnectWorkflow/`, `SSMConnectKit/Tests/SSMConnectWorkflowTests/` - make the editor's SSH proxy build and run on Windows and Linux: its lease validation, owner and build checks, channel authorization and plugin supervision move to the shared layer on the lease owner port (T16), the client services and the platform's private files, with the macOS proxy unchanged in behavior; done: proxy tests with fake services pass on macOS, Linux and Windows, including refusal of an expired lease, a lease of another build and a lease whose owner is gone before any AWS call (AC-17)
  - Evidence: 2026-11-21. `EditorProxy` (SSMConnectWorkflow) holds the proxy's rules in their original order, all before any AWS call: validate the owner-only lease against the lease-owner port, require the owner's build, refuse an expired lease with a recovery request. Then it authorizes the channel (silent refresh, the same running instance, the key push, the SSH session), runs the plugin on its own stdio while the lease stays current, and keeps the failure messages. On macOS, `RemoteSSHProxyRuntime` keeps its API as a facade with `ApplicationLeaseOwner`, POSIX files and the SDK services. `OwnerOnlyFiles.posix` moves to the shared layer (no Darwin import; lock fields set by name, so Glibc's layout works). `ssm-connect-proxy` is now built on every platform: on Windows and Linux with `ProcessLeaseOwner`, the platform's owner-only files and the client services, never signing in interactively. `EditorProxyTests` (5 tests: expired lease with a recovery request, another build and an unrecorded build, owner gone, all with no AWS call; a valid lease authorized in order with the plugin run; the restart message) passed in swift:6.4.2-noble with the proxy linked, on w11-sandbox and on MacBook-Pro, where the 320-test package suite passed and `scripts/release.sh` built the app with `Contents/Helpers/ssm-connect-proxy`.
- [x] T20 `windows/src/SSMConnect.App/` - the WPF shell reapplied from `ce24cf2` without connection rules: settings, tray, profile files, clipboard, notifications, startup, and launching VS Code, DCV Viewer and browsers at the helper's request; done: a UI drive-through test shows every action reaching the helper as a command (AC-11, AC-14)
  - Evidence: 2026-11-21. The shell holds no connection rules: `ShellController` sends each tray action (sign in, connect, disconnect, stop workstation, open VS Code, start and stop web forwards, open the browser) and each settings action (list, save, use, import profiles, install editor setup) to the helper as its command through `HelperHost`, shows the helper's failure text on a failed, rejected or stopped command, and turns the helper's shell events into Windows calls behind `IShellPlatform`: open an https URL, launch VS Code, DCV Viewer or the browser, set the clipboard and clear it after a delay, and notify. `TrayIcon` and `TrayIcons` are reapplied from `ce24cf2`, with the state names the helper sends; `StartupRegistration` writes the per-user Run value from the settings window. `dotnet test windows\SSMConnect.slnx` on w11-sandbox (Windows 11, .NET SDK 10.0.404): 15 passed, 0 failed, including `ShellDriveThroughTests.EveryTrayAndSettingsActionReachesTheHelperAsItsCommand` (clicks every menu item and invokes every settings button through UI Automation peers on an STA dispatcher; the fake helper received all 13 commands and no error was shown), `HelperRequestsReachWindowsThroughTheShell` and `StartupRegistrationTests`. Untested here: a real desktop session with Explorer's notification area (T27 acceptance); the browser launch request starts Chrome only, with the SOCKS proxy and a private profile, until T28 adds the other managed browsers.
- [x] T21 `packaging/windows/`, `.github/workflows/release.yml` - restructure the release workflow to create the tag and GitHub Release before platform jobs, with the macOS job uploading its existing assets, and add the Windows job: a per-user WiX MSI with the Restart Manager close prompt, WinGet manifest hashed from the built MSI, and notices; done: a dispatched run on a test tag creates the release first without the latest mark, the macOS job marks it latest after its ZIP unless a newer release has one, inside the queued `release-latest` concurrency group, the macOS and Windows jobs upload independently, a rerun of a job uploads only missing assets and changes no published one, the manifest validates, and the unpacked MSI holds the helper, runtime and notices (AC-21, AC-24)
  - Evidence: 2026-11-22.
    - **Workflow:** `release.yml` resolves the version (GitVersion, or a manual `test_tag` built as a prerelease), tags it, reusing a tag already on the commit, and creates the GitHub Release with `--latest=false` before any platform job. Then `macos` (unchanged build, `release.sh`), `windows` and `macos-latest` run. `macos-latest` sits in the `release-latest` concurrency group with `cancel-in-progress: false` and marks the newest non-prerelease release that has a macOS ZIP. Choosing the newest release with a ZIP, rather than "mine unless a newer one has a ZIP", gives the same result, and a pending run that GitHub replaces with a later one loses nothing. `scripts/release/release-assets.sh` holds the shared steps; `upload-missing` skips names the release already holds and never passes `--clobber`. `bash scripts/release/test-release-assets.sh` (fake `gh`, 12 checks) passes, and fails when the version sort or the `--latest=false` flag is broken.
    - **Windows package:** `packaging/windows/Build-Release.ps1` stamps one build ID into the shell (assembly metadata), the helper and the proxy (`InstalledBuild.swift`, restored afterwards). It builds both Swift products in release mode and copies the Swift runtime DLLs they import (20, found by walking PE import tables; static linking fails for want of curl and libxml2). It publishes the shell self-contained and adds the hash-verified plugin, `LICENSE.txt` and `ThirdPartyNotices.txt` (Swift, ICU, SwiftCrypto, Yams, LibYAML, .NET). Then WiX 6.0.2 builds the per-user MSI, and `Write-ReleaseMetadata.ps1` writes the SHA-256 file and the WinGet manifest from that exact file and runs `winget validate`. With the full UI, the MSI's Restart Manager dialog offers only "Close SSM Connect" or Cancel. Without it, `util:CloseApplication` detects the running shell and the install stops before changing anything. The shell answers Restart Manager through `SessionEndWindow` and stops its helper with `HelperHost.ShutdownAsync`; `SessionEndWindowTests` and `ShutdownAsksTheHelperToEndThenEmptiesItsJobAndStartsNoReplacement` pass among 17 shell tests on w11-sandbox and on the hosted runner. These were written together with the change and not first seen failing.
    - **Dispatched runs on test tags** (prereleases, deleted afterwards): run 44949116397 (`v0.0.0-t21.1`) created the release with no assets while both platform jobs were still building, with v0.7.1 still latest. Its ZIP arrived from the macOS job, and `macos-latest` left v0.7.1 latest because a newer release has a ZIP. The Windows jobs of the next runs found four defects, each fixed in its own commit: a pwsh pipeline hang on build servers (6e67e70), the settings selection race (f7ccab3, test seen failing first), a leaked native exit code (4a80eb7), and a rerun's checksum and manifest describing its non-reproducible rebuild instead of the published MSI (f383788, f9653b9).
    - **Final run 44963791951** (`v0.0.0-t21.6`, f9653b9): every job passed. The Windows job uploaded the MSI and checksum independently of the macOS ZIP. `Test-Package.ps1` passed on the runner: the unpacked MSI holds the shell, helper, proxy, runtime, plugin and every notice; the helper starts with only System32 on PATH and reports `0.0.0-t21.6+f9653b91c8ef`; the manifest pins the MSI's hash; a silent install works, a silent reinstall while SSM Connect runs is refused with 1603 and leaves it running, the helper ends with the shell, and reinstall and uninstall leave no folder. After the `.sha256` asset was deleted, a rerun of the Windows job rebuilt an MSI with SHA-256 EF4747DB… but continued with the published one (25D6BC85…). It kept the MSI ("Kept the published …") and uploaded only the checksum, which came out byte-identical to the deleted one (digest 2319c3a3…). The manifest artifact pins 25D6BC85…, and the ZIP and MSI assets kept their IDs and timestamps.
    - **Untested:** marking a new latest release on GitHub (only the "a newer release has a ZIP" branch ran live; the marking itself is covered by the fake-`gh` checks and first runs on the next real release); the interactive Restart Manager dialog and an upgrade over a running older version (AC-21, T28); WinGet submission, which waits for a `WINGET_TOKEN` secret and until then keeps the validated manifest as a run artifact.
- [x] T22 `SSMConnectKit/Sources/SSMConnectLinux/` - core-side Linux adapters, composed into the helper's command table (T48): user-only atomic files, key-value store, plugin and SSH process launch, VS Code, Chrome and Zen discovery with per-platform pinned versions, and the build-ID and plugin-hash check of the exact file before every launch; done: adapter tests pass on Fedora 43 and Ubuntu 24.04 (AC-19, AC-16, AC-17)
  - Evidence: 2026-11-22.
    - **Linux adapters:** SSMConnectLinux holds `LinuxPaths` (settings in `$XDG_CONFIG_HOME/ssm-connect`, state in `$XDG_STATE_HOME/ssm-connect`, relative values ignored), `LinuxKeyValueStore`, `LinuxTools` (plugin and proxy beside the helper; ssh, ssh-keygen, `code` and `dcvviewer` on PATH, then their install folders) and `LinuxBrowserDiscovery` (Chrome from Google's packages through `--version`, Zen's tarball install through application.ini). The pinned versions stay empty until T29. User-only files are `LinuxPrivateFiles` in SSMConnectWorkflow, beside the Windows writer: folders mode 0700 owned by the user, files through an exclusive mode-0600 temporary that is synced and renamed, and a symbolic link or another user's file refused. `BrowserPrivateFiles` uses it on Linux; macOS keeps its writer. The JSON key-value store is shared as `FileKeyValueStore` (Windows and Linux), and Zen's version reader as `BrowserVersions.zen`.
    - **Installation check:** `InstalledBuild.marker` holds the build ID in one literal, so it appears in every executable, and `InstalledBuild.pluginSHA256` records the bundled plugin's hash (nil in development builds). Before each launch, `InstallationCheck` refuses an executable without this build's marker, or a plugin with another hash, as "SSM Connect was updated; restart it", and a missing file as "SSM Connect was removed; quit it". The helper applies it to the plugin before the port-forward and web-forward tunnels start, and to the proxy and plugin before opening VS Code; the proxy applies it to the plugin before starting it. `HelperComposition.production` now composes Windows and Linux from one body with a per-platform `Adapters` value, and the helper registers its command table on Linux. `Build-Release.ps1` fetches the plugin first and stamps its hash with the build, and `Test-Package.ps1` checks that the helper and proxy carry both. On w11-sandbox the package build passed with them.
    - **Tests:** written first and seen failing on swift:6.4.2-noble for want of `InstallationCheck`, `InstallationChange`, `InstalledBuild.marker`, `LinuxPrivateFiles`, `LinuxPaths` and `LinuxKeyValueStore`. `scripts/linux/test-in-containers.sh all` (committed; Fedora 43 from `fedora43.Containerfile` with swift.org's signature-checked 6.4.2 Fedora 41 build, which runs on Fedora 43, since swift.org publishes no Fedora 43 build of 6.4.2) passed 62 tests in 8 suites on Ubuntu 24.04.5 and on Fedora Linux 43: 12 Linux adapter tests, 6 installation-check tests, 3 launch tests (a replaced or removed plugin is refused before anything starts, and the built helper carries its marker), and the existing helper, workflow and AWS suites. The Windows suites passed on w11-sandbox (58 tests), and the macOS package suite on MacBook-Pro (320 tests, plus the helper, workflow and AWS suites). The CI helper job now runs SSMConnectLinuxTests on Ubuntu.
    - **Untested here:** a real Fedora or Ubuntu desktop session (T29). The check of the helper file before the shell starts it belongs to the shell hosts: T24 on Linux, and the Windows host, which today relies on the handshake's build refusal and reports a missing helper as core unavailable rather than removed.
- [x] T23 `linux/tests/helper_host_test.cpp` - failing tests for the helper host: a transient systemd user service bound to the shell's scope, creating that scope when missing, stop and wait empty before a replacement, the restart limits, single instance, and user apps in their own transient scopes; done: they fail because the host does not exist (AC-18, AC-27)
  - Evidence: 2026-11-22. `linux/tests/helper_host_test.cpp` (Qt Test) holds two suites. `HelperHostTest` drives the host with a fake spawner and a manual clock, as the Windows host's tests do: the handshake and one terminal result, the build refusal with no replacement, a first helper that never handshakes leading to "SSM Connect core unavailable" with no restart, one automatic restart that empties the old unit before the replacement starts and Retry after it, the re-arm after ten healthy minutes, a missed heartbeat, an in-flight command failing with "core stopped" and never resent, a confirmed cancel, an unconfirmed cancel replacing the helper after ten seconds, and shutdown. `SystemdContainmentTest` runs against the user's systemd instance, with `fake_helper` and `scope_probe` built beside it. It checks the helper is the main process of an `ssm-connect-helper-*.service` with `BindsTo=` and `After=` on the shell's scope, that a shell started in a service creates its own `app-ssm-connect-*.scope`, that stopping the unit ends the helper's child before it reports empty, that killing a shell whose helper is SIGSTOPped ends the helper's unit within 10 seconds, single instance through a D-Bus name, and user applications in their own `app-ssm-connect-*.scope`. `scripts/linux/shell-tests.sh` builds `linux/` in the Fedora 43 image (`fedora43-shell.Containerfile`: gcc-c++, CMake, Ninja, Qt 6.10 development packages) and runs the tests on the host; it fails at CMake generation because `src/helper_host.cpp` and the other host sources do not exist.
- [x] T24 `linux/src/helper_host.cpp` - the helper host; done: T23 passes (AC-18, AC-27)
  - Evidence: 2026-11-22.
    - **Host:** `HelperHost` (`linux/src/helper_host.cpp`) keeps the Windows host's rules on Qt's event loop: a handshake limit running from before the hello, a heartbeat each interval, one automatic restart for a helper that completed its handshake, re-armed after ten healthy minutes or by Retry, "core stopped" for in-flight commands, a cancel that replaces an unconfirming helper after ten seconds, and shutdown.
    - **Containment:** `SystemdHelperSpawner` starts each helper through `systemd-run --user --pipe` as the main process of `ssm-connect-helper-<uuid>.service`, with `BindsTo=` and `After=` on the shell's scope and `TimeoutStopSec=5`. The shell's pipes are the helper's stdin and stdout. It ends a helper with `systemctl --user stop` and reports empty once the unit is inactive or gone. `ensureOwnScope` moves a shell that is not in a scope into a new `app-ssm-connect-<uuid>.scope` through `Manager.StartTransientUnit`. `SingleInstance` owns a session-bus name and has a second launch call `Activate`. `UserApplications` starts programs with `systemd-run --user --scope`.
    - **Defect found:** the tests found that the `systemd-run --pipe` client, which waits in the shell's scope, outlived a killed shell, so the scope never emptied and a SIGSTOPped helper survived. It now gets `PR_SET_PDEATHSIG`, so it ends with the shell.
    - **Tests:** `scripts/linux/shell-tests.sh` on this Fedora 43 workstation (Qt 6.10.3, the user's systemd instance) passed 10 of 10 host-logic tests and 6 of 6 native containment tests, three runs in a row. The SIGSTOPped helper's unit and processes were gone within 10 seconds of killing its shell. No `ssm-connect-*` or `app-ssm-connect-*` unit remained afterwards.
    - **Untested here:** Ubuntu 24.04 natively, and the shell's own use of these pieces (T25).
- [x] T25 `linux/src/`, `linux/qml/` - the Qt 6 shell with a StatusNotifierItem tray, launching VS Code, DCV Viewer and browsers at the helper's request; done: a UI drive-through test shows every action reaching the helper as a command (AC-11, AC-14)
  - Evidence: 2026-11-22.
    - **Shell:** like the WPF shell, it holds no connection rules. `ShellController` (`linux/src/shell_controller.cpp`) sends each tray action (sign in, connect, disconnect, stop workstation, open VS Code, start and stop web forwards, open the browser) and each settings action (list, save, use and import profiles, set up VS Code) to the helper as its command, and shows the helper's failure text on a failed, rejected or stopped command. It turns the helper's shell events into calls on `ShellPlatform`.
    - **Platform:** `LinuxShellPlatform` starts xdg-open (https only), VS Code, DCV Viewer and Chrome, each in its own `app-ssm-connect-*.scope`. It sets the clipboard and clears it after a delay, and notifies through the tray.
    - **Tray, settings and entry point:** `Tray` uses `QSystemTrayIcon`, which registers a StatusNotifierItem on Linux desktops, with Settings, Retry Core and Quit. `linux/qml/Settings.qml` is the settings window, and `StartupRegistration` writes an XDG autostart entry. `main.cpp` takes the single-instance name, ensures the shell's scope, and starts the helper from `libexec/ssm-connect` through `SystemdHelperSpawner`.
    - **Tests:** `scripts/linux/shell-tests.sh` (Fedora 43, Qt 6.10.3, offscreen) passed 3 of 3 shell tests, beside the 16 host tests. `everyTrayAndSettingsActionReachesTheHelperAsItsCommand` triggers every menu item and clicks every settings button through QML. The fake helper received all 13 commands in order, the saved profile kept its ID with the edited role, Use sent that ID after the reload kept it selected, and no error was shown. `helperRequestsReachLinuxThroughTheShell` checks the six shell requests and a state event, and `startingAtSignInIsAnXdgAutostartEntry` checks the autostart file. The test fakes moved to `linux/tests/fakes.h`, shared with the host tests.
    - **Untested here:** the shell with the real helper in a desktop session (T29). Zen and Use My Browser start from the shell only after T29; until then the shell reports that they are not available on Linux, as the Windows shell does.
- [x] T26 `packaging/linux/`, `.github/workflows/release.yml` - the Linux job: `.rpm` and `.deb` whose maintainer scripts only run non-fatal cache refreshes, with notices; done: the Linux job builds and uploads both on a test tag, publishes with the macOS job failed, and the package inspection in the AC-21 and AC-24 rows passes (AC-21, AC-24)
  - Evidence: 2026-11-22.
    - **Packages:** `packaging/linux/build-packages.sh` fetches the Session Manager plugin through `scripts/fetch-plugin-linux.sh` (version 1.2.835.0, package and binary SHA-256 pinned), stamps the build and the plugin's hash into a copy of the Swift package, and builds the helper and proxy with the static Swift runtime on each distribution. Each distribution gets its own build because the system libcurl's symbol versions differ: a binary built on Ubuntu required `libcurl.so.4(CURL_OPENSSL_4)`, which Fedora does not provide. It then builds and tests the Qt shell against each distribution's Qt (6.10 on Fedora 43, 6.4 on Ubuntu 24.04, which needed `setpriv --pdeathsig` instead of a Qt 6.6 API) and packages `SSMConnect-<version>-fedora43-x86_64.rpm` and `SSMConnect-<version>-ubuntu24.04-amd64.deb`. Both carry the shell, the helper, the proxy, the plugin, the desktop entry, the icon, `LICENSE`, `ThirdPartyNotices.txt` and the plugin's notices, and neither has maintainer scripts: the distributions' own triggers refresh the desktop database and icon cache.
    - **Package checks:** `packaging/linux/test-packages.sh` checks that there are no scriptlets and that every file and notice is present, that both executables carry the marker and the plugin hash, and that the helper reports the build. It installs each package over an older one on a clean Fedora 43 and Ubuntu 24.04 container with the distribution resolving the dependencies, checks that no library is missing and that the shell starts and keeps running on a session bus, and then uninstalls, checking that the program files are gone and the user's settings remain.
    - **Release job:** `release.yml` gains the `linux` job, which reuses published packages on a rerun, and a test-only `fail_job` input.
    - **Dispatched run 44973381483** (`v0.0.0-t26.1`, `fail_job=macos`, 8653fb9): the macOS job failed on request and `macos-latest` was skipped, while the Windows and Linux jobs published the MSI, RPM and DEB with their checksums, and v0.7.1 stayed latest. The Linux job's shell tests passed on both distributions (16 host and 3 shell tests each, with the 6 systemd tests skipped in the containers), and every package check passed. After the RPM's checksum was deleted, a rerun of the Linux job reused both published packages ("Using the published …"), ran the checks on them, kept the RPM, DEB and DEB checksum, and uploaded only the RPM checksum, byte-identical to the deleted one (digest a072884a…).
    - **Untested here:** the packages on a Fedora or Ubuntu desktop, with a systemd user instance and a tray (T29).
- [x] T46 `SSMConnectKit/Sources/SSMConnectKit/Auth/STSIdentityResolver.swift`, `SSMConnectKit/Sources/SSMConnectKit/Auth/STSPresigner.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/Auth/STSIdentityResolverTests.swift` - the production STS identity resolver sends through the AWS client's `getCallerIdentityARN` and its presigned URL; done: a resolver test with an injected transport shows the client's transport in use, the `amazonaws.com.cn` host in a China region, and a single attempt on 503 and on a lost connection, and the full macOS package suite passes (AC-28, AC-20)
  - Evidence: 2026-11-21 on MacBook-Pro (macOS 26.6.2), from a copy of the tree in /tmp. Before the change `swift test --package-path SSMConnectKit --filter STSIdentityResolver` failed to build ("extra argument 'transport' in call"): the resolver had no client transport and sent through its own URLSession. After it, `swift test --package-path SSMConnectKit` passed 302 tests in 37 suites. The resolver tests show one GET to `sts.eu-central-1.amazonaws.com` through the injected transport, `sts.cn-north-1.amazonaws.com.cn` for cn-north-1, one attempt on HTTP 503 (`stsRejected`) and on a lost connection, and `noArn` without an `<Arn>`; the presigner's known-answer URL is unchanged and a China region presigns for the `.cn` host. Beyond the listed files: the test target depends on SSMConnectAWSClient to inject the transport, and the presigner now throws for a region the client's resolver refuses, so its two callers in `ConnectionStateMachine.swift` gained `try` inside blocks that already handle errors, after `resolve` has used the same region.
- [x] T36 `SSMConnectKit/Package.swift`, `SSMConnectKit/Package.resolved`, `SSMConnectKit/Sources/SSMConnectAWS/` - switch macOS to the client and remove aws-sdk-swift and aws-crt-swift from the package; done: the complete macOS package suite and `scripts/release.sh` pass, the documented macOS flows run natively on the client, and the resolved package graph has no aws-sdk-swift, aws-crt-swift or Smithy module (AC-28, AC-20)
  - Evidence: 2026-11-22.
    - **Switch:** the macOS composition (`MacOSWorkflow.swift`) and the editor bridge now use `ClientAuthProvider.macOS()` (the device authorization page opens with NSWorkspace), the client EC2, SSM, Secrets Manager and Instance Connect services, `AWSErrorText`, and the client's authorization rules. The SDK-backed services, `AWSAuthProvider` and `SDKErrorText` are deleted, and Package.swift no longer names aws-sdk-swift. On the Mac, `swift package resolve` removed 24 pins and changed none, leaving swift-asn1, swift-crypto and Yams. The fixture recorder in `SSMConnectKit/Tools/FixtureRecorder` keeps its own SDK pin as a development tool outside the app's graph.
    - **Ported tests:** before deleting the SDK tests, their scenarios were ported to the client tests, which run on every platform: offline and cancelled refresh, a revoked token, an invalid refresh or role request, an adopted shared sign-in, a rejected device grant, missing role credentials, a 401 role failure, renewal inside the lead time, start and stop, the pending deadline, SSH session parameters, the SSM online timeout, an incomplete session and a binary-only secret. The client services tests moved from the macOS-only target to `SSMConnectAWSTests`.
    - **Differences found:** three ported tests failed first, each for a difference from the SDK path: a GetRoleCredentials reply without credentials, an incomplete StartSession reply, and an invalid region, whose error rendered as "…ResolveError error 0". The client now reports `AuthError.missingRoleCredentials`, `SSMError.malformedSessionResponse` and "Invalid region: <region>", as the SDK path did.
    - **Suites:** the macOS package suite passed on MacBook-Pro (macOS 26.6.2): 275 tests in 35 suites, with 31, 27 and 15 tests in the AWS, workflow and helper suites. Linux passed 86 tests in 9 suites on Ubuntu 24.04 and Fedora 43, Windows passed all its suites on w11-sandbox, and the AWSClient package passed 34 tests.
    - **Release build:** `scripts/release.sh` built, verified and packaged the app (9.6 MB ZIP). Neither the app executable nor the editor proxy contains an aws-sdk-swift, aws-crt-swift or Smithy string or symbol, and the app links no non-system library. The app's ThirdPartyNotices gains SwiftCrypto, and the README's architecture section describes the client.
    - **Live run:** `scripts/live-macos-flows.sh` ran the documented flows natively on the client against the owner's IAM Identity Center profiles, with the device code approved through auth-refresh's admin lane after one Okta Verify tap. Results: sign-in returned role credentials; a desktop connect to the multi-user workstation resolved it by tag, waited for SSM, started a session, opened the plugin tunnel on a free port, passed the HTTPS readiness check, received DCV credentials from an identity token, and disconnected cleanly; web forwards pushed the key, opened SSH over SSM, and listened on SOCKS and one local forward until stopped; and the editor channel probe carried three concurrent SSH command channels through the editor proxy with a lease the running app owns, a channel after 65 seconds, the end of a held channel when its lease was removed, and a reconnect with a renewed lease. The probe's leases now record the owner's build, which T16 made required.
    - **Untested here:** the single-user desktop, whose workstation no longer resolves by its tag, so its Secrets Manager password path ran only against fakes; the interactive app UI (T27).
- [x] T27 `docs/specs/cross-platform-client.spec.md` - macOS native acceptance: the AC-20 flows, the AC-26 upgrade and rollback scenario, and the macOS parts of the AC-12 to AC-19 and AC-25 rows, and each of the 12 AWS requests but GetSecretValue once against AWS on macOS; done: an evidence line under each criterion exercised (AC-28, AC-20, AC-26, AC-12, AC-13, AC-14, AC-15, AC-16, AC-17, AC-18, AC-19, AC-25)
  - Evidence: 2026-11-24, MacBook-Pro (macOS 26.6.2), the release build of a3eedf9's tree plus the macOS browser pins (0.1.0, `scripts/release.sh`, ad hoc signed) installed in place of 0.7.1 after SSM Connect's preferences, Application Support folders, `~/.ssh/config` and the 0.7.1 app were backed up; the menu driven through System Events. `swift test --package-path SSMConnectKit` on the Mac passed 381 tests (275 in 35 suites, 55, 33, 18). AC-12: Connect took the multi-user desktop to connected in 9 s (identity resolved, the agent ensured the user's session), DCV Viewer started and held three established channels through the tunnel, which DCV opens only after authenticating; Disconnect ended the plugin and freed the port. StopInstances: Stop Workstation's confirmation stopped the instance; StartInstances: Connect on the stopped instance was refused by AWS with InsufficientInstanceCapacity for about 25 minutes, then started it, reached running in 6 s and connected in 26 s. AC-13: with DCV Viewer moved aside, Connect stayed connected with the missing-Viewer message and no Viewer; web forwards served the dashboard through 4466 (HTTP 200) and an outside site through SOCKS 11080 (HTTP 200), and Open VS Code launched VS Code through the bundled proxy. AC-15: the build renewed the SSO token through the refresh grant at 14:57Z without asking to sign in (cache rewritten 0600). AC-16: Chrome 158.0.8127.37 and Zen 1.24.3b, newer than the previous pins, ran in Separate Browser mode, each in its own 0700 profile folder with a PAC that sends only the private suffix through SOCKS 11080 and everything else direct (Zen's `failover_direct` false); in Use My Browser mode on a scratch Zen profile, Apply was refused while any Zen ran ("Close this browser yourself ... SSM Connect never force-closes browsers"), then with Zen closed wrote only the owned proxy preferences, Open Browser launched Zen on that profile, and Restore removed them (the owner confirmed the two dialogs at the Mac, which SSH could not reach); the macOS pins move to these versions. AC-18: a normal Quit with the desktop, web forwards and the editor active left no plugin, ssh or proxy process; `kill -9` of the app left the desktop plugin and the web forwards' ssh with its plugin and key folder running, as 0.7.1 does in the same test (#39). AC-19: none of the cached access token, refresh token or client secret appeared in the preferences, Application Support, the app's unified log for two hours, any process's arguments or the temporary folder; the current app's folders are 0700 and its files 0600. AC-25: with the bundled plugin moved out of the app, Connect, Turn On Web Forwards and Open VS Code were each refused naming the Session Manager plugin, with no sign-in or AWS step in the log, no child process and no configuration change; with the plugin back, the positive control signed in, resolved and started the plugin. AC-26 rollback: 0.7.1 reinstalled read the profiles, editor lease and recovery notice the build wrote; the preferences were restored with the app quit through `defaults import` and compared identical after 0.7.1's relaunch, and `~/.ssh/config` was unchanged. Not exercised natively on macOS: readiness failure and agent rejection, the deeper editor scenarios (concurrent windows, dirty buffers, replacement), profile file attach (the ProfileStore tests run on macOS's own file system) and macOS cancellation and logout.
      Progress: 2026-11-22, on MacBook-Pro (macOS 26.6.2) with the owner's profiles, the device code approved through auth-refresh's admin lane.
      - **AC-26:** with SSM Connect's preferences, Application Support folder, `~/.ssh/config` and the 0.7.0 app backed up, `brew upgrade --cask ssm-connect` installed the current release (0.7.1), and its menu showed the multi-user profile authorized, the editor lease, Reconnect Existing Workspace with its recovery notice, Restore Editor Setup and web forwards off. The build from e574f96 replaced it and showed the same menu state.
      - **AC-20 flows in the upgraded app, driven through its own menu with System Events:** Connect took the multi-user desktop through authenticating, resolving, waiting for SSM and tunneling, the agent ensured the user's DCV session, and the app reached connected in 8.7 seconds; Disconnect ended it; web forwards connected and were turned off; Open VS Code ran VS Code's SSH channel through the app's own `ssm-connect-proxy` and its plugin on `AWS-StartSSHSession`. Quitting the app ended the proxy and plugin.
      - **Rollback:** `brew reinstall --cask ssm-connect` restored 0.7.1, which showed the same menu state, and its Open VS Code carried the editor channel through its own proxy again. Against the backup, the profiles, attachments, portable documents, settings, active profile and last instance ID were byte-identical, and the editor recovery document had the same keys and values.
      - **AWS requests on macOS through the client (T36 live run and these flows):** RegisterClient, StartDeviceAuthorization, CreateToken, GetRoleCredentials, DescribeInstances, DescribeInstanceInformation, StartSession (port forward and SSH), SendSSHPublicKey and the presigned GetCallerIdentity.
      - **Remaining:** StartInstances and StopInstances (they need the workstation stopped and started), GetSecretValue (the single-user profile's workstation no longer resolves; since 2026-11-23 covered by its fixtures and client tests instead, owner decision), and the macOS parts of the AC-12 to AC-19 and AC-25 rows.
      - **Force-quit (AC-18), 2026-11-24:** with the desktop and web forwards connected and the editor open, `kill -9` of the app left the desktop's session-manager-plugin listening on 8443 and the web forwards' ssh (SOCKS 11080 and the 4466 forward) with its plugin child running under launchd, and the temporary SSH key folder in place, on the refactored build and on 0.7.1 alike; the editor proxy ended. They were ended and the folder removed by hand (#39).
- [x] T28 `docs/specs/cross-platform-client.spec.md` - Windows 11 x64 native acceptance of the AC-12 to AC-19, AC-21, AC-23, AC-25 and AC-27 rows, and each of the 12 AWS requests but GetSecretValue once against AWS on Windows 11 x64; done: an evidence line under each criterion exercised (AC-28, AC-12, AC-13, AC-14, AC-15, AC-16, AC-17, AC-18, AC-19, AC-21, AC-23, AC-25, AC-27)
  - Evidence: 2026-11-24, the evidence lines under AC-12 to AC-19, AC-21, AC-23, AC-25, AC-27 and AC-28 carry the Windows 11 results recorded above, with T62, T66, T72, T73, T77, T78 and T80, and each names what Windows did not establish.
      Progress: 2026-11-22, on w11-sandbox (Windows 11 x64, pve VM 103) signed in as `m`, a local administrator whose apps run unelevated, with automatic sign-in (PDS `Set-AutoAdminLogin`), DCV Viewer from AWS's MSI, the owner's multi-user profile imported through the settings window, and the SSO session seeded from the Mac. The tray and settings window were driven with UI Automation from a task in the interactive session.
      - **Install, upgrade and removal (AC-21):** the full-UI MSI upgrades t28.1 to t28.5 showed the files-in-use prompt with only Close SSM Connect and Cancel. With a desktop connected, Cancel exited 1602 and left t28.4 installed and connected on its port; Close ended the shell, helper and plugin sessions and installed t28.5 (exit 0), while the VS Code and DCV Viewer windows kept running. Removal while connected behaved the same way: Cancel left it installed and connected (1602); Close removed it, after one Restart Manager retry prompt raised while VS Code's Remote-SSH relaunched the proxy, and OK finished it (exit 0). On the test release `v0.0.0-t28.7` (run 45005641238, 5e010aa), `winget install --manifest` from its validated manifest needed SmartScreen's More info and Run anyway for the unsigned MSI, then installed build `0.0.0-t28.7+5e010aa3f1b0`, which connected, disconnected and quit; `winget install` over the prior candidate worked the same way. That upgrade, from a VM build made with Swift 6.4.3 to the CI build with 6.4.2, removed eight runtime DLLs and left the helper unable to start: fixed by laying down every file (2bc0375, with a regression check in `Test-Package.ps1` seen failing on t28.7 and passing on t28.8). `winget uninstall` could not find the install until the manifest named the MSI's product code (9627abf); with it, `winget uninstall --manifest` removed the program folder and Start menu entry. Profiles, settings, the editor setup and known hosts stay, as intended. A failed upgrade: with SSM Connect closed, Cancel pressed during the t28.7 upgrade of t28.8 once 33 files had been copied (after RemoveExistingProducts) exited 1602; rollback left t28.8 registered with all 26 files, its user state byte-identical, and it then connected and disconnected.
      - **Desktop (AC-12, AC-23):** tray Connect reached connected in about 7 seconds with the bundled plugin running, the local port listening and DCV Viewer launched; after the one-time server identity check (Trust and Connect, as on macOS) the Viewer showed the authenticated workstation desktop. Disconnect ended the plugin and freed the port. The DCV connection file is deleted five seconds after launch (5e010aa).
      - **Web forwards (AC-13, AC-23):** Start Web Forwards brought up ssh with SOCKS on 11080 and the 4466 forward; the forward and SOCKS each reached the workstation's dashboard, and SOCKS reached an outside site. Stop Web Forwards ended ssh, freed both ports and removed the temporary key folder. This first failed on the temporary key (2ac2453) and works with the in-process key.
      - **Editor (AC-17, AC-23):** after Set Up VS Code wrote the `~/.ssh/config` Include, Open VS Code started VS Code, whose Remote-SSH asked once for the remote platform and then connected through SSM Connect's `ssm-connect-proxy` and its plugin (status bar `SSH: ssm-connect-...`, the remote server found running). This first failed on the single-quoted ProxyCommand (814716e).
      - **Quit, crash and helper loss (AC-18, AC-27):** with the desktop, web forwards and the editor all active, Quit SSM Connect left no helper, plugin, ssh or proxy process, temporary key, lease or connection file; VS Code and DCV Viewer kept running (fixed in 5e010aa, which runs the workflows' quit work when the helper ends). Killing only the shell by PID ended the helper, all three plugin sessions, both ssh processes and VS Code's proxy, started no replacement and freed every port; the two keys and the lease it could not clean up grant nothing, as the lease's owner is gone and the instance accepts a pushed key for 60 seconds only. The helper owns no TCP or UDP endpoint and no named pipe. Killing the helper three seconds into a connect started one replacement and no plugin in the next 40 seconds; a second kill left the core unavailable until Retry Core, as designed. The tray kept showing "tunneling" after that kill until f6eda7c.
      - **Capability refusal (AC-25):** with the bundled plugin removed and the helper's outbound connections blocked and audited by a Windows Firewall rule (Filtering Platform Connection and Process Creation auditing on), Connect, Start Web Forwards and Open VS Code were each refused naming the Session Manager plugin, with no connection attempt logged, no process started and no configuration file changed. A positive-control helper that sends the STS identity request before its preflight logged one blocked attempt (event 5157) under the same check.
      - **Secrets and permissions (AC-19):** every file and folder under SSM Connect's state folder has a protected DACL granting only the user (`known-hosts`, which ssh writes, inherits that). The SSO token cache had the profile's inherited ACL because the client's 0600 chmod does nothing on Windows; it is now written owner-only on every platform (0ac4662, tests seen failing on Windows first). During listProfiles, connect and disconnect, none of the cached access token, refresh token or client secret appeared in the 16 helper frames or its diagnostics, nor in any of 60 files SSM Connect owns (state, program folder, temporary files); the DCV launch event carries only the connection file's path. A temporary second local user, logged on with LogonUser and impersonated, was denied reading the settings, lease, PAC, SSO cache file and a temporary private key, and listing the state and cache folders; the user was deleted afterwards.
      - **Silent renewal (AC-15):** with the cached access token marked expired and its refresh token kept, Connect renewed it through CreateToken's refresh grant, wrote the new token and reached connected, with no browser opened or sign-in asked.
      - **Rejected refresh and explicit sign-in (AC-15):** once the IAM Identity Center session ended, CreateToken's refresh grant was refused (400 InvalidRequestException) and Connect waited for an explicit sign-in, as designed, but the tray only said "authenticating". With 6dc219d the tray reads "Sign in required" and the user is told once to choose Sign In with SSO (confirmed on t28.12). Sign In with SSO then opened the device page; approved through auth-refresh's admin lane with the code checked against the one SSM Connect showed, it signed in, and Connect went through to connected. The connect that had been waiting since before the earlier, unapproved device codes expired had ended with them, so the resume of a pending action is shown by the helper test in 6dc219d rather than natively.
      - **Sign-out (AC-18):** signing out with web forwards and VS Code active left two keys and a lease. WPF exits at WM_QUERYENDSESSION before the shell's WM_ENDSESSION hook (09b654e stops the helper in OnExit; the Linux helper handles SIGTERM, test seen failing first), and an instrumented build showed Windows ending the windowless helper before the shell's request reached it; with d00c87f the helper's hidden window runs its quit work at WM_ENDSESSION, and both a normal sign-out (`shutdown /l` in the session) and a forced one (`logoff`) left no key or lease.
      - **Profile files (AC-14):** saving an attached profile only changed the local copy on Windows and Linux; 38248d3 saves it through the shared checked save, asks for formatting consent once and offers the file's version on a conflict. Natively, the first save of the attached `workstation.json` was refused for consent and then written with it. That save also gave the file's folder a protected DACL for the user alone, which locked the Windows Installer service out of it (1619); afcdea1 replaces only the file, as macOS does.
      - **Managed browser (AC-16):** Open Browser started Chrome with all traffic through SOCKS, decided by the shell; with 8355af1 the helper builds macOS's command line, and Chrome 158.0.8127.37 (now pinned) opened in its own protected profile folder with the PAC that sends only the private suffix through SOCKS, with the user's Chrome profile and the system proxy untouched.
      - **First launch after an install:** the helper's first start after installing took 14 seconds while Defender checked the unsigned executable, beyond the 10-second handshake, so SSM Connect came up "core unavailable"; with 6b9f162 the installer runs it once and the first start took 67 ms. "Core unavailable" was also seen once on a first start shortly after a reboot and not reproduced.
      - **AWS requests on Windows through the client:** CreateToken (refresh grant), GetRoleCredentials, DescribeInstances, DescribeInstanceInformation, StartSession (port forward and SSH), SendSSHPublicKey and the presigned GetCallerIdentity.
      - **AWS requests on Windows, added:** RegisterClient, StartDeviceAuthorization and CreateToken's device grant (the Sign In with SSO above).
      - **Open finding, cancelled upgrade:** after an upgrade is cancelled or fails and rolls back, the previous product stays installed but loses its upgrade code registration, so the next upgrade installs beside it and a later uninstall leaves its files (reproduced on w11-sandbox with t28.18 and t28.7, then a copy of t28.18 under a new product code). Removing the old product late (afterInstallExecute) kept the registration but made a full-UI upgrade fail writing the first file (error 1310), so the early schedule stays until the cause is known. Seen again on 2026-11-23 (T62): a silent install of t62.1 while t28.22 still ran failed with 1603, and later uninstalls left every file because a product no longer installed (1605, `{EF0A1EEE-…}`, one of the earlier copies) was still recorded as a client of each component; with those stale component references removed (the keys backed up first), t62.2's package test passed all 61 checks. Then, with t62.6 and a copy of it under a new product code installed as the prior version: a silent upgrade refused while SSM Connect ran (1603), a failure injected by a deferred custom action right after RemoveExistingProducts (1603, the log showing the removal and then the rollback), and a cancel at the full UI's Restart Manager prompt (1602) each left the prior version installed and registered with its files, and the next upgrade replaced it and uninstalled with no program folder left. Over SSH the finding does not reproduce; from the signed-in session (unelevated) it does: the failure after RemoveExistingProducts rolls back, but the rollback cannot rewrite the prior product's registration under the Installer's per-user UserData keys (error 1406, access denied), so its files return unregistered and a later uninstall leaves them. A copy of the MSI that removes the prior product after InstallFinalize instead kept the prior version installed and registered through the same failure, upgraded and uninstalled cleanly, from the same session.
      - **Disconnect during Connect (AC-18):** the Linux runs (T29) found that Disconnect while connecting was refused as busy in both shells. With 8efc7dd and 3ded8ec on t28.22, Disconnect pressed when the tray showed tunneling brought it to disconnected within two seconds with no plugin process or listener left, and the next Connect reached connected with the Viewer. The plugin count read 0 at tunneling as well, so this run does not show the plugin already running when the cancel came; ubuntu-sandbox showed that part.
      - **Stop and start (AC-28):** with the owner's approval of 2026-11-22, on t28.22 through the tray: Connect, then Stop Workstation sent StopInstances and the tray showed disconnected; EC2 reported the instance stopped after about 7 minutes; Connect then sent StartInstances, waited for running and reached connected 30 seconds later; Disconnect left no plugin. The tray stopped the workstation without the confirmation macOS asks for, which AC-29 now covers.
      - **Remaining:** GetSecretValue (no single-user workstation resolves; since 2026-11-23 covered by its fixtures and client tests instead, owner decision), the open finding above (T63), and sleep for AC-18 (T65).
- [x] T29 `docs/specs/cross-platform-client.spec.md` - Fedora 43 and Ubuntu 24.04 native acceptance of the same rows, and each of the 12 AWS requests but GetSecretValue once against AWS on Fedora 43 and Ubuntu 24.04; done: an evidence line under each criterion exercised (AC-28, AC-12, AC-13, AC-14, AC-15, AC-16, AC-17, AC-18, AC-19, AC-21, AC-23, AC-25, AC-27)
  - Evidence: 2026-11-24, the evidence lines under the same criteria carry the Fedora 43 and Ubuntu 24.04 results recorded above, with T62, T66, T74, T75 and T79, and each names what Linux did not establish (the Ubuntu suspend, T65, among them).
      Progress: 2026-11-22, Fedora 43 KDE Plasma Desktop Edition (x86_64, the owner's management workstation) in a headless Plasma session (KWin's virtual backend with kded for the StatusNotifierWatcher), the tray driven over D-Bus (dbusmenu) and the settings window through AT-SPI; the SSO session copied from w11-sandbox.
      - **Install and upgrade (AC-21):** `dnf install` of the prior candidate, then of 0.0.0-t29.1, t29.2 and t29.3 over it, each reporting its build from the installed helper.
      - **Helper start:** the shell never reached its helper ("core unavailable"): the hello written while QProcess was still starting it was dropped (44e823e), and after Retry Core the tray could stay at "Starting…" because a new helper at a freed helper's address was taken for it (a177dda). Both have tests that failed first.
      - **Desktop (AC-12, AC-13):** Connect reached connected with the bundled plugin on the local port; Disconnect ended it. AWS's DCV Viewer package for RHEL 9 cannot install on Fedora 43 (it needs ICU 67, libicuuc.so.67), so the Viewer launch is not tested here; without a Viewer the tunnel stays up, as AC-13 requires.
      - **Web forwards (AC-13):** ssh with SOCKS on 11080 and the 4466 forward; both reached the workstation's dashboard and SOCKS an outside site; the key folder was 0700 and the key 0600.
      - **Editor (AC-17):** Set Up VS Code (pressed through AT-SPI) added the Include to `~/.ssh/config`; Open VS Code started VS Code, whose Remote-SSH resolved the SSM Connect host through `ssm-connect-proxy` and found the remote server running.
      - **Quit and containment (AC-18, AC-27):** Quit with web forwards and the editor on left no ssh, plugin, helper, shell, temporary key, lease or helper unit. With the helper frozen by SIGSTOP, killing the shell ended the helper's unit, the helper and the plugin within 0.33 seconds and freed the port.
      - **Plugin removed (AC-25):** with the bundled plugin moved away, connect, startWebForwards and openEditor were each refused naming the plugin, with no network connect, no process started and no configuration file changed (strace of connect and execve, files hashed before and after). The positive control, the same trace with the plugin in place, recorded the connect.
      - **Silent renewal (AC-15):** with the cached access token marked expired, Connect renewed it through the refresh grant (written 18:02Z, mode 0600) and connected without asking to sign in.
      - **Later builds:** `dnf install` of t29.8 over t29.3 reported its build; the rows below ran on t29.8.
      - **Sign In with SSO (AC-15, AC-28):** the helper's signIn registered a new client, started the device authorization and, once the device page was approved through auth-refresh's admin lane with its code checked against the helper's, received the token through CreateToken's device grant and reported ready after 27 seconds; the cache was rewritten 0600.
      - **Profile files (AC-14):** an attached copy of the profile file (mode 0640) through the helper's commands: the first save was refused for formatting consent; with consent the file was replaced through a rename (new inode), kept 0640 and left no temporary file; after a change outside SSM Connect the save failed with fileConflict and left the file as changed; applying the file's changes loaded its version.
      - **Secrets and permissions (AC-19):** with Connect, web forwards and VS Code active, none of the cached access token, refresh token or client secret appeared in SSM Connect's settings or state, the shell's log, the user journal or any process's arguments. Every folder SSM Connect made is 0700 and every file it wrote 0600; `known-hosts`, which ssh writes, is 0644 inside a 0700 folder. The shared `~/.aws/sso/cache` folder, made earlier by other tools, keeps its 0755.
      - **Sign-out (AC-18):** logging out stops the user's application scopes; stopping the shell's scope with Connect, web forwards and VS Code active took 324 ms, and the helper's quit work removed both temporary keys and the lease, with no ssh, plugin, helper, shell or helper unit left.
      - **Remaining on Fedora:** the AC-16 row: Fedora's Zen is a Flatpak, which managed browsing does not support, and Google's Chrome is not installed there.
      Progress: 2026-11-22, Ubuntu 24.04 on a new VM, ubuntu-sandbox (pve 104, a linked clone of the 9100 template, ubuntu-desktop-minimal), in a headless GNOME Shell 46 session (`--headless --virtual-monitor`, the AppIndicator extension for the tray); the tray driven over D-Bus as on Fedora.
      - **Install and upgrade (AC-21):** `apt install` of the prior candidate, then of 0.0.0-t29.3 to t29.8 over it, each reporting its build from the installed helper.
      - **Desktop (AC-12, AC-13):** Connect reached connected and started AWS's DCV Viewer 2026.0.14555 (DEB, SHA-256 checked). The first Viewer start in the fresh session took about 70 seconds, longer than the five seconds after which SSM Connect deletes the connection file, so that Viewer found no file; a copy of the file reached the certificate prompt (the same SHA-1 fingerprint as on Windows), and after Trust & Connect the workstation desktop. Every later Connect started the Viewer, which opened the desktop by itself. Open finding for the owner: the five-second deletion assumes a Viewer that starts within that time.
      - **Web forwards (AC-13):** ssh with SOCKS on 11080 and the 4466 forward. The forward and SOCKS both reached the workstation's dashboard server, and SOCKS reached outside sites (an HTTPS fetch of example.com was refused by the workstation network's filter, others returned 200); the key folder was 0700 and the key 0600.
      - **Editor (AC-17):** Qt's accessibility tree stayed empty in this headless GNOME session, so the setup ran as the helper's installEditorSetup command, the command Set Up VS Code sends, which wrote the Include. Open VS Code from the tray started `code --new-window --remote ssh-remote+ssm-connect-<profile>` in its own scope. VS Code 1.147 cannot open a window in this session (its Xwayland hangs on connect and Electron ignores the Wayland hint), so the same command line ran with `--ozone-platform=wayland`: Remote-SSH resolved the host through `ssm-connect-proxy`, found the existing server and connected.
      - **Managed browser (AC-16):** with web forwards on, Open Browser hung the helper. Foundation's Process on Linux waits for every child on one thread, and when ssh closed its inherited descriptors that thread sat in waitpid for ssh, so the chrome --version probe was never reaped and the helper ignored stdin EOF and SIGTERM (gdb thread dump). 4b4f38b waits for each child on its own; its test failed first. After it, Chrome 158.0.8127.36 (pinned in af0e2d1) opened in its own 0700 profile folder with the PAC that sends only the private suffix through SOCKS 11080 and everything else direct; Chrome's default folder gained only its crash report folder.
      - **Cancellation (AC-18):** a helper whose stdin closed four seconds into Connect exited and left its plugin running: a cancelled start never ended the plugin (65218a5, test failed first). With t29.6 the same run reached tunneling, was cancelled and left no plugin. Disconnect pressed during Connect was refused as busy and the connect carried on (8efc7dd lets Disconnect cancel a running Connect in both shells; tests failed first on Linux and on w11-sandbox).
      - **Quit and containment (AC-18, AC-27):** Quit with web forwards and the editor on ended the shell and helper within 956 ms and left no ssh, plugin, proxy, helper, shell, temporary key, lease, helper unit or listener. With the helper frozen by SIGSTOP, killing the shell made the helper's unit inactive after 37 ms, and the helper and plugin were gone after 351 ms with the port freed.
      - **Plugin removed (AC-25):** as on Fedora, all three actions were refused naming the plugin, with 0 network connects, 0 processes started and 0 configuration files changed; the positive control traced 33 connects.
      - **Cancellation, continued:** with t29.7, Disconnect during tunneling ended the plugin and freed the port, and the next Connect reached connected; the tray kept showing tunneling, because a cancelled connect sent no further state (3ded8ec waits for the teardown and sends its state; the helper test failed first). With t29.8 the tray showed disconnected 90 ms after Disconnect.
      - **Sign In with SSO (AC-15, AC-28):** as on Fedora, RegisterClient, StartDeviceAuthorization and CreateToken's device grant, approved through the admin lane with the code checked, ready after 37 seconds, the cache rewritten 0600.
      - **Profile files (AC-14):** the same run as on Fedora gave the same results: consent first, a rename that kept 0640 and left no temporary file, the conflict refused with the file untouched, and the file's version applied. Importing the same file again was refused as already attached.
      - **Secrets and permissions (AC-19):** the same search as on Fedora found no token or secret. SSM Connect's folders are 0700 and its files 0600, except ssh's `known-hosts`; Chrome's own files in the managed profile folder keep Chrome's modes inside the 0700 folder. A helper killed with SIGKILL leaves its temporary key folder (0700, key 0600); EC2 Instance Connect accepts a pushed key for 60 seconds only, so it gives no reusable access.
      - **Sign-out (AC-18):** stopping the shell's scope with Connect, web forwards and VS Code active took 332 ms and left no key, lease, process, unit or listener.
      - **Open finding for the owner:** the Windows and Linux shells lack three actions macOS has: deleting a profile, Restore Editor Setup (which removes the owned Include) and Stop Remote Access; the helper has no command for any of them. On Fedora the Include was removed by hand after the run.
      - **Environment notes:** the headless GNOME Shell crashed once (signal 11 in its init.js) and was restarted; the Viewer and VS Code limits above belong to this headless session.
      - **AWS requests on Fedora and Ubuntu (AC-28):** the connect, web forwards and editor flows that sent CreateToken's refresh grant, GetRoleCredentials, DescribeInstances, DescribeInstanceInformation, StartSession (port forward and SSH) and SendSSHPublicKey on Windows ran on both, and Sign In with SSO sent RegisterClient, StartDeviceAuthorization and CreateToken's device grant.
      - **Stop and start (AC-28):** with the owner's approval of 2026-11-22, through the helper's commands on t29.8 (`~/.local/share/ssm-acceptance/workstation-power.sh`): on Fedora, Connect and stopWorkstation sent StopInstances, the instance was stopped after about 9 minutes, and the next Connect sent StartInstances and connected about 30 seconds later; on Ubuntu, the same stop, and the next Connect started the stopped instance (running 51 seconds later) but then failed because the plugin did not open the local port within its 15 seconds. That wait is the same on macOS (`SSMConnectMacOS/SSHTunnel.swift:64`, `BundledPluginTunnel`), and the workflow retries only a desktop that is not ready yet, not a plugin that missed its port, on every platform; the same miss happened once on a running instance on Fedora. Observation for the owner, not a Windows or Linux difference.
      - **Remaining on Linux:** GetSecretValue (as on Windows, covered by its fixtures and client tests since 2026-11-23), and sleep for AC-18 (T65).
- [x] T31 `docs/specs/cross-platform-client.spec.md` - inspect each built dependency graph and artifact for duplicate production workflows and for any aws-sdk-swift, aws-crt-swift or Smithy module, and rebuild each platform's release path on its own; done: AC-11 and AC-24 evidence lines, and an AC-28 evidence line combining the T37-T40 parity results, the T27-T29 native operation results and these inspections (AC-11, AC-24, AC-28)
  - Evidence: 2026-11-24, with the progress lines above, the AC-11, AC-24 and AC-28 evidence lines combine these inspections, the T37 to T40 parity results and the T27 to T29 native results; AC-28's line records that GetSecretValue rests on fixtures by owner decision.
      Progress: 2026-11-22, the Windows and Linux part. Resolved package graphs: SSMConnectKit, its AWSClient package and the helper spike pin only swift-asn1, swift-crypto and Yams; aws-sdk-swift, aws-crt-swift and smithy-swift appear only in `SSMConnectKit/Tools/FixtureRecorder`, the development tool that records SDK fixtures and is not built into any artifact. Built artifacts: in the t29.8 `.deb` and `.rpm` (helper, editor proxy, Qt shell) and the files installed from the t28.22 MSI, no name of an SDK, CRT or Smithy module occurs (strings and Select-String for AWSSDK, AwsCommonRuntimeKit, aws_c_common, ClientRuntime, SmithyHTTPAPI and AWSClientRuntime), while the helpers carry SSM Connect's own client (about 2,100 to 2,300 SSMConnectAWSClient symbols); the Qt and WPF shells carry none. Duplicate workflows: the shell sources (2,327 lines of C# and C++) contain no AWS call, endpoint or workflow logic. Remaining: the macOS artifact, rebuilding each release path on its own, and `project.yml`'s comment that still says aws-sdk-swift is declared in the package.

The parity revision (accepted 2026-11-23) adds T50 to T62. AC-30 comes first because it is small; each failing test precedes the change that makes it pass.

      Progress: 2026-11-24, the macOS part. In the release build of the macOS app (`scripts/release.sh`, 0.1.0 with the new browser pins), none of the three Mach-O files (SSMConnect, ssm-connect-proxy, session-manager-plugin) contains a name of an SDK, CRT or Smithy module (AWSSDK, AwsCommonRuntimeKit, aws_c_common, ClientRuntime, SmithyHTTPAPI, AWSClientRuntime, aws-crt-swift, smithy-swift). SSMConnect and the proxy each carry 356 SSMConnectAWSClient symbols, and `otool -L` lists only system libraries. Each release path was rebuilt on its own that day: macOS through `scripts/release.sh` (the ZIP and its SHA-256), Windows through `Build-Release.ps1` (MSI t62.7 and its validated WinGet manifest), and Linux through `packaging/linux/build-packages.sh` (t62.8 `.rpm` and `.deb`, with the shell tests run in each image). `project.yml`'s comment now says the package reaches AWS through its own SSMConnectAWSClient, with no AWS SDK linked. Remaining: the AC-11, AC-24 and AC-28 evidence lines.
- [x] T50 `SSMConnectKit/Tests/SSMConnectHelperTests/HelperCommandTests.swift` - failing helper tests for the DCV window: the default is 120 seconds, connect reports connected while the file exists, the file is gone after an injected window, stdin EOF through `HelperExit` removes a waiting file, a connect removes an untracked file older than the window, two connects 10 seconds apart and a five-minute forward clock change keep the helper's own file until its deadline, and the missing-Viewer message names the Windows or Linux install; done: `swift test --filter HelperCommandTests` fails on exactly these cases on Linux (AC-30)
  - Evidence: 2026-11-23, `swift test --filter HelperCommandTests` in swift:6.4.2-noble: 19 tests, and exactly the four new cases fail for the stated reasons: the window constant is 5 seconds, the waiting file survives `HelperExit.end`, the 200-second-old leftover survives a connect, and the missing-Viewer message names `/Applications` and brew. The reconnect case passes already, because today's helper never sweeps on connect; it guards the T51 sweep against deleting a live file. The tests need three seams added with today's behavior: `ShellDCVLauncher.viewerReadWindow` (still 5 seconds), an injectable clock and an empty `removeWaitingFiles()`, and a `quit:` handler on `HelperRuntime` (default `.shared`) so a test ends one helper without running other fixtures' quit work, which had stalled the parallel suite.
- [x] T51 `SSMConnectKit/Sources/SSMConnectHelperCore/ShellRequests.swift`, `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift`, `SSMConnectKit/Sources/SSMConnectWorkflow/DCVLaunching.swift` - the 120-second window, the helper's record of its own files, quit cleanup registered with the quit handlers, the connect sweep and the per-platform message; done: T50 passes on Linux and on w11-sandbox, and the macOS launcher and message tests pass unchanged on the Mac (AC-30)
      Progress: 2026-11-23, the helper keeps each connection file 120 seconds on its own task, remembers the files it keeps, removes them in its quit work (registered on the runtime's quit handler) and sweeps untracked files older than the window at each connect; the missing-Viewer message names the Windows MSI or the Linux packages, and macOS keeps its text and its 5-second launcher. T50 passes: `swift test` in swift:6.4.2-noble passes every suite (43 helper tests), and the same package suite passes on w11-sandbox (`kittest.ps1`, 40 helper tests). Remaining: the macOS launcher and message tests on the Mac, which is offline.
  - Evidence: 2026-11-23, on the baseline Mac (Apple Swift 6.4) from a copy of the branch's package: `swift test --filter "DCVLauncherTests|ConnectionStateMachineTests"` ran 39 tests in 3 suites and all passed, among them the macOS launcher's write, open and delete after 5 seconds, its no-Viewer and failed-open cases, and "a missing DCV Viewer keeps the tunnel up with a warning", unchanged. With T50 passing on Linux and w11-sandbox, AC-30's per-platform parts are covered.
- [x] T52 `docs/specs/cross-platform-client.spec.md` - on ubuntu-sandbox with the T51 build, log the session out and in so the Viewer starts cold, then Connect; done: an AC-30 evidence line showing the desktop opened with no copied file (AC-30)
  - Evidence: 2026-11-23 on ubuntu-sandbox with t29.9: the headless GNOME session restarted and the page cache dropped (`echo 3 > /proc/sys/vm/drop_caches`) before starting SSM Connect; tray Connect reached connected after 28 seconds, the connection file in `~/.local/state/ssm-connect/DCV` was present every 10 seconds until about 110 seconds after connected (120 seconds after the launch) and gone at the next sample, and the Viewer showed the workstation desktop (screenshot) with no copied file. Limitation: this Viewer started within seconds, so the 70-second cold start of T29 did not recur; a Viewer that slow is covered by the helper test that the file stays for 120 seconds. Before the run, all SSO sessions had expired overnight and the admin lane's portal session with them; the owner approved an Okta number push, and the helper's signIn then completed on Fedora and Ubuntu in 15 seconds each.
- [x] T53 `contracts/macos-parity.json`, `scripts/check-macos-parity.mjs` - the inventory of every macOS menu, settings, profile editor, log and About control (title, file and symbol, when it is offered and enabled, and its helper command, `shell`, or cancel-type entry with its no-command form) and the check that reads the macOS views; done: the check fails for the removed clipboard auto-clear entry, an unlisted control in a copy of a view and an unknown control type, and passes on the real views (AC-29)
  - Evidence: 2026-11-23, `node scripts/check-macos-parity.mjs` against the real views: "107 controls, all in the inventory" (exit 0). With the clipboard auto-clear entry removed from a copy of the inventory it reports "no inventory entry for SettingsView.swift|Stepper|Clear copied password after …" (exit 1); with `Button("Export Log")` added to a copy of `LogView.swift`, "no inventory entry for LogView.swift|Button|Export Log" (exit 1); with a `Slider` added, "unknown control type Slider" (exit 1). The check matches brackets to name closure-label controls by their `.help` or label text, counts `portField` call sites as text fields, and reads alert buttons; each inventory entry carries its helper command, `shell`, `part_of` its parent for a confirmation button, or a cancel-type entry with its workflow and no-command form, plus when macOS offers and enables it.
- [x] T54 `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - failing tests: every inventory command is in the helper's command table, and each new command keeps its macOS rule (delete refused for the last profile, the active profile moving to the first remaining one, the attached file left untouched, `cancelEditorRecovery` clearing a pending replacement and automatic recovery with no command running, `cancelForwardingRecovery`, and unrelated workflows left running); done: they fail on the missing commands (AC-29)
  - Evidence: 2026-11-23, `swift test --filter ParityCommandTests` in swift:6.4.2-noble (the checkout mounted whole, so the test reads `contracts/macos-parity.json`): all 7 tests fail. The inventory test reports 27 commands the helper lacks (applyBrowserSetup, applyWebChanges, approveForwardingReplacement, approveReplacement, cancelEditorRecovery, cancelForwardingRecovery, clearLog, copyPACURL, copyPassword, deleteProfile, detachProfile, duplicateProfile, exportProfile, listAWSConfigProfiles, locateProfileFile, openForward, reconnect, reconnectWorkspace, renewEditorAccess, restoreBrowserSettings, restoreEditorSetup, retryAuthorization, revealPACFile, reviewFileChanges, saveLocalCopy, saveSettings, stopRemoteAccess); the rule tests fail on the unknown command after their setup holds, for example a replacement waiting for review after the second Open VS Code, and editor recovery running with no command. `MockEC2Service` gains `resolveDelay` so a test can act while a workflow waits.
- [x] T55 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift` - the profile and settings commands: add, duplicate, delete, import from `~/.aws/config`, export, save a local copy, review and apply outside changes, locate file, detach, and reading and saving the app settings (connect on launch, reconnect, clipboard auto-clear); done: their T54 tests pass (AC-29)
  - Evidence: 2026-11-23, `swift test --filter "ParityCommandTests|HelperCommandTests"` in swift:6.4.2-noble: the delete, attached-file and duplicate tests pass (the last profile is refused with `lastProfile`, the first remaining profile becomes active, the attached file's bytes are unchanged, the copy is "Workstation Copy" with a new identity). The helper gains deleteProfile, duplicateProfile, listAWSConfigProfiles, previewProfileFile (the Open Profile File preview), exportProfile, saveLocalCopy (stored or edited profile), reviewFileChanges, locateProfileFile, detachProfile and saveSettings, and listProfiles returns the settings. The table test now requires the table to equal the original commands, the inventory's commands and previewProfileFile, so it fails until T56 and T57 add the rest, as do the cancel and inventory tests.
- [x] T56 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift` - the connection and editor commands and state: retry authorization, copy password, reconnect, reconnect existing workspace, renew editor access, approve replacement, `cancelEditorRecovery`, stop remote access, restore editor setup, and events for pending changes, connection details, the masked password, the lease and recovery lines and a pending replacement; done: their T54 tests pass (AC-29)
  - Evidence: 2026-11-23, `swift test --filter "ParityCommandTests|HelperCommandTests"` in swift:6.4.2-noble: both `cancelEditorRecovery` tests pass (a replacement waiting for review after Open VS Code cleared with the desktop still connected, and editor recovery started by the workflow ended), and the earlier helper tests still pass. The helper gains retryAuthorization, copyPassword, reconnect (followed like Connect), reconnectWorkspace, renewEditorAccess and approveReplacement (followed until the editor settles, a cancel ending the recovery), cancelEditorRecovery, stopRemoteAccess and restoreEditorSetup, an editor state (idle, opening, recovering, renewing, replacementPending, active), and a `details` event with what the macOS menu reads: the masked password, connection details, pending changes, the lease, recovery and replacement lines, the editor setup, and the web forwards state, replacement and forwards. The first admitted command starts that stream, so nothing reaches the shell before the handshake.
- [x] T57 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift`, `SSMConnectKit/Sources/SSMConnectHelperCore/ShellRequests.swift` - the web forwards and log commands: turn on and off, approve forwarding replacement, `cancelForwardingRecovery`, open a local forward, copy PAC URL, reveal PAC file through a new `reveal` shell request, apply browser setup with the browser mode choice, restore browser settings, apply changes, and reading and clearing the log with its events; done: their T54 tests pass and every inventory command is in the table (AC-29)
  - Evidence: 2026-11-23, `swift test` in swift:6.4.2-noble with the checkout mounted: every suite passes (50 helper tests), including the inventory test (every command contracts/macos-parity.json names is in the table), the table test (the table holds exactly those, the original commands and previewProfileFile) and `cancelForwardingRecovery` (web forwards stop with the desktop still connected). The helper gains approveForwardingReplacement and applyWebChanges (followed until web forwards settle), cancelForwardingRecovery, openForward, copyPACURL, revealPACFile through a new `reveal` shell request, applyBrowserSetup, restoreBrowserSettings, getLog and clearLog; Show Log's inventory entry names getLog. Limitation: Use My Browser has no shared setup outside macOS, and no Windows or Linux Zen is pinned, so applyBrowserSetup is refused by the missing browser capability before any change, and restoreBrowserSettings has nothing to restore there.
- [x] T58 `linux/tests/shell_test.cpp`, `linux/tests/fakes.h` - failing Qt drive-throughs from the inventory: every control exists and sends its command after macOS's confirmation; visibility and enabled state in disconnected, connecting, connected and recovering states, with unavailable controls sending nothing; cancel-type controls cancelling a running command and sending their no-command form otherwise; and a delayed completed Open VS Code result followed by one `cancelEditorRecovery`; done: `scripts/linux/shell-tests.sh` fails on exactly these (AC-29)
  - Evidence: 2026-11-23, `scripts/linux/shell-tests.sh`: helper_host_test (13) and shell_test pass, and the new `parity_test` fails all five cases for the stated reasons: no Linux control for the first inventory entry, no command sent for it, availability not following the inventory's rule (Connect not offered when disconnected), Disconnect not cancelling a running Reconnect, and no cancel frame for a late Open VS Code. The test reads `contracts/macos-parity.json` (mounted at the same path in the build container and on the host, and at `/contracts` by the package build), evaluates each entry's new machine-readable `offered_when` and `enabled_when` rule over the helper's details and the shell context in disconnected, connecting, connected and recovering states, and drives the controller and tray with the in-process fake helper. The controller gains a controls table (empty for now), `isOffered`, `isEnabled`, `trigger` and `runCommand`, and stores the `details` event; the platform gains `choose`, `chooseFolder`, `chooseSaveFile` and `reveal`. The helper's details gain `editor.active` and `web.pac`, which the rules read. Correction found while writing the rules: macOS offers Disconnect only while connected (`MenuContentView.swift:94-103`) and has no way to stop a Connect in progress, so the earlier statement that macOS lets Disconnect stop a Connect (8efc7dd) was wrong; with parity the Windows and Linux trays offer Disconnect only while connected too, and its cancel path stays as a defence.
- [x] T59 `linux/src/`, `linux/qml/` - the Linux shell controls: tray items with their availability, the settings section, the full profile editor, the profile and file actions, the attachment actions, the log and About windows, the `reveal` request and the cancel handling; done: T58 passes on Fedora (AC-29)
  - Evidence: 2026-11-23, `scripts/linux/shell-tests.sh` on fedora-43: helper_host_test 13, containment 9, shell_test 10 and parity_test 7 (its five cases) pass. The controller's table is generated from the inventory by `scripts/generate-shell-controls.mjs` (94 controls; confirmation buttons are served by the platform's dialogs); it evaluates each rule over the helper's details and the shell context, asks macOS's confirmations (labels and texts now in the inventory), asks for a browser mode or previews a profile file as macOS does, runs the setup consent before the first Open VS Code, cancels a running command for a cancel control and follows up once when the result was not cancelled, and serves shell-only controls (settings, log, About, links, the editor). The tray is built from the menu controls with their ids, labels, visibility and enabled state, plus one Open item per local forward. The QML windows follow the macOS layout: the settings window (startup, connection and clipboard settings, profiles with Use, add, import from ~/.aws/config, duplicate, delete, the Files menu, Edit), the profile editor with every field, the log and About; a new test loads all four with no QML warning, and caught three syntax errors in the editor. The settings window's Set Up VS Code button is gone: macOS has none, and Open VS Code asks for that consent on first use.
- [x] T60 `windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs`, `windows/tests/SSMConnect.App.Tests/HelperHostTests.cs` - the same failing drive-throughs for the WPF shell; done: they fail on w11-sandbox on exactly these (AC-29)
  - Evidence: 2026-11-23, `dotnet test windows/tests/SSMConnect.App.Tests` on w11-sandbox: 28 tests, 23 pass and the five new `ParityTests` fail for the stated reasons: no tray item for the first inventory entry, no command sent for it, availability not following the inventory's rule (the machine action not offered when disconnected), a cancel control not cancelling the running command (timeout), and no single follow-up after a late Open VS Code result. The tests sit in a new `ParityTests.cs` beside the existing drive-throughs, mirror `linux/tests/parity_test.cpp`, find `contracts/macos-parity.json` above the test binary and drive the controller, tray and windows with the in-process fake helper, which can now answer a command by id. The seams they need exist with no behaviour: a `ShellControl` record and the generated `ParityControls.g.cs` (94 controls), the controller's `Controls`, `Control`, `Details` (stored from the `details` event), `IsOffered`, `IsEnabled`, `TriggerAsync` and `RunCommandAsync`, the platform's `Choose`, `ChooseProfileFile`, `ChooseFolder`, `ChooseSaveFile` and `Reveal`, empty profile editor, log and About windows, and a `SettingsWindow(controller, platform)` constructor.
- [x] T61 `windows/src/SSMConnect.App/` - the Windows shell controls, as T59; done: T60 passes on w11-sandbox (AC-29)
  - Evidence: 2026-11-23, `dotnet test windows/tests/SSMConnect.App.Tests` on w11-sandbox: 28 of 28 pass, the five `ParityTests` among them, and `scripts/linux/shell-tests.sh` on fedora-43 still passes every suite (13, 9, 10 and 7). The controller now evaluates each inventory rule over the helper's details and the shell context, words labels as macOS does, asks macOS's confirmations, asks for a browser mode or previews a profile file, runs the setup consent before the first Open VS Code, cancels a workflow's running command for a cancel control and follows up once when the result was not cancelled, keeps the profiles, settings and attached files from listProfiles, and serves the shell-only controls through events. The tray is built from the menu controls with their ids as tags and automation ids, refreshed on every details event and when it opens, with one Open item per local forward. The settings window, profile editor, log and About windows follow the macOS layout with every control named by its inventory id, and the platform gains a choice dialog, file, folder and save pickers, and Explorer's reveal; the `reveal` request now reaches it. The existing drive-throughs move to the new controls (the tray's Connect, Show Log and About; Duplicate, Edit and a setting in the settings window), and saving now reloads the profiles, as on Linux. Two test fixes: the presence test gives the windows rows (a profile, an importable profile, a draft with a suffix and a forward), since row controls exist only with rows, as on macOS, and the command test waits for the expected command instead of a fixed 150 ms, which was too short on this VM under parallel load. Correction to T59: the Linux controller did not route the helper's `reveal` request to the platform, so Reveal PAC File did nothing there; it now does, and the Linux request drive-through covers it.
- [x] T62 `docs/specs/cross-platform-client.spec.md` - with T57, T59 and T61 built, exercise each new control once natively on w11-sandbox, Fedora 43 and Ubuntu 24.04 against the owner's profile; done: an AC-29 evidence line per platform (AC-29)
  - Evidence: 2026-11-23, Windows 11 (w11-sandbox, MSIs t62.3 to t62.6, each passing every `Test-Package.ps1 -Install` check), driven through UI Automation by automation id from a task in the interactive session, against the owner's multi-user profile: About with its three links and the states legend; Show Log with the connection events and Clear; the four settings (each saved, and Launch at login writing and removing the Run value); Use; Duplicate and Delete; Add a blank profile and Cancel; Import from ~/.aws/config (a test config, removed afterwards) opening the editor; Open Profile File with macOS's preview and Attach File; Reload / Review Changes showing the outside change with Keep Pending; Apply External Changes with its confirmation (the stored target changed and changed back); Export Profile (a YAML file written); Locate File; the editor's pickers, toggles, port fields, Add and Remove domain and forward, Choose Profile Folder (cancelled) and Save with the formatting consent; Save a Local Copy; Detach. Connected: Connect (DCV Viewer opened), Reconnect, Stop Workstation's confirmation declined, Turn On and Off Web Forwards, Open Dashboard (Local), Copy PAC URL (the PAC URL on the clipboard), Reveal PAC File (Explorer in WebForwards with the PAC file selected, t62.6), Open Browser (Chrome on SSM Connect's profile folder), the documentation link, Open VS Code (VS Code connected), Renew Editor Access, Stop Remote Access and Restore Editor Setup with their confirmations (the Include removed), Open VS Code asking the setup consent and adding it back, Apply Changes with its confirmation (SOCKS moved to 11081 and back), Disconnect and Quit (no shell, helper, plugin or ssh left). The VM's Edge opens no window for any launched URL, PowerShell's `Start-Process` included, so the links and the forward page show no browser window there.
  - Evidence: 2026-11-23, Fedora 43 (packages t62.1 to t62.7) in the headless KWin session, the tray driven over dbusmenu and the windows through AT-SPI: the tray offered Connect on a fresh start; About and its links, Show Log and Clear; the settings toggles saving through the accessible Toggle action (t62.6) and Launch at login writing and removing the autostart entry; Duplicate and Delete (one press, one profile, t62.7); Add a blank profile and Cancel; the ~/.aws/config import menu; Open Profile File with the preview and Attach File, Locate File and Export Profile through the Qt file dialog; Reload / Review Changes with Keep Pending; Apply External Changes; the editor's toggles and buttons with the Save consent; Save a Local Copy; Detach; Use. Connected: Connect, Reconnect, Stop Workstation's confirmation declined, web forwards on and off, Open Dashboard (Local), Copy PAC URL (the PAC URL on the clipboard), Open VS Code, Renew Editor Access, Stop Remote Access, Restore Editor Setup removing the Include and Open VS Code's consent adding it back, the log, Disconnect. Chrome is not installed here, so Open Browser started no browser.
  - Evidence: 2026-11-23, Ubuntu 24.04 (packages t62.6 and t62.7) in the headless GNOME session, in Dutch, the same way: About, Show Log and Clear, the settings toggles and Launch at login, Duplicate and Delete, Add a blank profile and Cancel, the import menu, Reload / Review Changes with Keep Pending, Apply External Changes with its confirmation (twice), the editor's toggles and buttons with the Save consent, Save a Local Copy, Detach, Use; connected: Connect, Reconnect, Stop Workstation's confirmation declined, web forwards, Open Dashboard (Local) opening Chrome at `http://127.0.0.1:4466/`, Reveal PAC File opening the WebForwards folder in Files, Open Browser starting the managed Chrome, the documentation link, Open VS Code, Renew Editor Access, Stop Remote Access and Restore Editor Setup with their confirmations, the log, Disconnect.
  - Defects the pass found, each fixed with a test seen failing first unless noted: Open <forward> was dropped by both shells, which opened https only (d6a8321); the Linux shell sent the helper no command at start, so the tray offered no Connect, and both shells now ask a ready helper for its details and gate helper controls on them (f1a2471); the Windows clipboard request ran on the host's reader thread, so Copy PAC URL threw, ended the reader and replaced the helper with every connection lost (1d4316d); Export Profile offered only `.ssmconnect` files, which the helper refuses, and Reload / Review Changes neither reloaded nor showed the outside changes (c9bf450, its tests not run failing first); Explorer opened Documents instead of selecting the PAC file (c5bc284); About showed 0.0.0 on Windows (c404610). Accessibility: Launch at login ignored UI Automation's Toggle on Windows (c404610); on Linux the profile rows had no press action (f8f74a8), the settings and editor checkboxes did not save on the accessible Toggle action (175bf9f), the port fields and pickers had no accessible name (d594793, 53c2faf), and on Ubuntu 24.04's Qt 6.4 no button or menu item clicked on its accessible press action (6d6bd24).
  - Not exercised natively: Retry Authorization, Set Up a Workstation, Copy Password, Reconnect Existing Workspace and the replacement and recovery controls (they need an unavailable authorization, no profiles, a single-user secret or a replaced workstation; the parity and helper tests cover them); Apply Browser Setup and Restore Browser Settings (Use My Browser needs Zen, not pinned on Windows or Linux); on Linux, typing into a text field and changing a picker (no keyboard input could be injected); on Ubuntu, the file pickers (GNOME's portal dialog is outside the app's accessibility tree, so the copy was attached through the helper for the steps after it). Incidents: on Fedora a failed row selection made the driver delete the owner's profile twice, once after its name was restored through a second helper that the shell's helper then overwrote; it was restored from its identical duplicate with the shell stopped, and the driver now selects rows by exact name and stops when one is missing. On w11-sandbox, stale component references left by the T28 product-code experiments kept every file after an uninstall until they were removed.

- [x] T63 `packaging/windows/Test-Package.ps1` - a package check that fails an upgrade through a copy of the MSI whose deferred custom action fails right after RemoveExistingProducts (confirmed in the installer log), and, with `-Interactive`, cancels another at the Restart Manager prompt, then upgrades again and uninstalls; done: run from the signed-in session against the current MSI it fails, the rolled-back prior copy losing its registration and the uninstall leaving files (AC-21)
  - Evidence: 2026-11-24, w11-sandbox, MSI t62.6 (MajorUpgrade after InstallInitialize), `Test-Package.ps1 -Install -Interactive` from a task in m's interactive session: every check passed but three. The failed upgrade exited 1603 with the prior version's removal and the rollback in the log and its files back, then failed "the rolled-back prior copy is still registered for the next upgrade"; the next upgrade and its uninstall left program files behind ("that uninstall leaves no program folder" failed after both the failed and the cancelled upgrade). The cancel at Restart Manager's prompt passed: exit 1602, SSM Connect still running, the prior copy still registered. The 29 orphaned component references were removed afterwards.
- [x] T77 `packaging/windows/Package.wxs`, `packaging/windows/Test-Package.ps1` - remove the prior version after InstallFinalize; the package check confirms that schedule and fails its test upgrade just before RegisterUser instead of right after RemoveExistingProducts; done: on the new MSI every `Test-Package.ps1 -Install -Interactive` check passes from the signed-in session and every `-Install` check over SSH (AC-21)
  - Evidence: 2026-11-24, MSI t62.7 (RemoveExistingProducts at 6601, after InstallFinalize at 6600), built from 60a97b8's sources. Over SSH, every `Test-Package.ps1 -Install` check passed (test exit 0). From m's session, every `-Install -Interactive` check passed (test exit 0): the schedule check; no custom action between RegisterUser and InstallFinalize; the upgrade over a higher-versioned runtime; the failure injected just before RegisterUser exiting 1603 after InstallFiles, with the rollback in the log, the prior copy still registered and its files back, the next upgrade replacing it, and the uninstall leaving no folder and no product; and Restart Manager's Cancel exiting 1602 with SSM Connect still running and the prior copy registered. With the old schedule, from the session, the same check fails earlier still. Both the t62.6 rebuilt from 0736077 and a copy of t62.7 whose only change is RemoveExistingProducts at 1501 fail their first upgrade over the higher-versioned prior copy: the helper exits with STATUS_ENTRYPOINT_NOT_FOUND, and the later checks cascade. The moved failure therefore could not be isolated on the old schedule, and the task no longer asks for it.
- [x] T78 `packaging/windows/Test-Package.ps1` - upgrade a prior copy carrying a deferred custom action that fails only while an upgrade removes it (`REMOVE~="ALL" AND UPGRADINGPRODUCTCODE`), and check the new version installed, registered and its helper starting, reporting whether the prior copy is still listed and what uninstalling both leaves; done: those checks pass on the new MSI from the signed-in session and over SSH, with the reported state recorded for each (AC-21)
  - Evidence: 2026-11-24, MSI t62.7, `Test-Package.ps1 -Install` runs this check last, after the interactive cancel, so its residue cannot touch the checks before it. A prior copy whose deferred action fails only under an upgrade (`REMOVE~="ALL" AND UPGRADINGPRODUCTCODE`) installed, and the upgrade over it exited 1603 with the new version installed and registered and its helper starting. Over SSH (elevated) the prior copy stayed listed, its own uninstall exited 0, and the new version's uninstall left no program folder and no product. From m's session (`-Interactive`) the prior copy was no longer listed, and the new version's uninstall left the program folder behind with no product of the upgrade code, the known limit Design states. Every check passed in both runs.
- [x] T79 `SSMConnectKit/Tests/SSMConnectLinuxTests/` - a test with a Chrome executable that records each start and reports an unsupported version: the real Linux browser discovery behind the helper's preflight refuses managed browsing naming the browser, and the only start recorded is `--version`; done: it passes in swift:6.4.2-noble and the Fedora 43 image, and fails when the preflight is bypassed (AC-25)
  - Evidence: 2026-11-24, `BrowserPreflightTests` builds the real `LinuxBrowserDiscovery` over a Chrome script that records each start and reports version 1.2.3.4, behind `ShellBrowserOpener.preflight` as the helper wires it: the preflight throws `CapabilityError.missing(.browser)`, the only recorded start is `--version`, and no browser profile folder is created. It passes in swift:6.4.2-noble (`scripts/linux/test-in-containers.sh noble SSMConnectLinuxTests`, 15 tests in 2 suites) and in the Fedora 43 image (default suites, 123 tests in 15 suites). With the preflight's check removed it fails ("an error was expected but none was thrown").
- [x] T80 `packaging/windows/Test-Package.ps1`, `README.md` - the package check confirms that no custom action of the package is sequenced between RegisterUser and InstallFinalize, and the Windows install section says that a failed upgrade keeps the previous version working and asks a user whose next upgrade is then refused to report it; done: the check passes on the new MSI and fails on a copy with a custom action in that window, and the guide says so (AC-21)
  - Evidence: 2026-11-24, `Test-Package.ps1` reads the MSI's InstallExecuteSequence and CustomAction tables and checks that no custom action of the package is sequenced between RegisterUser and InstallFinalize. It passes on t62.7 over SSH and from the session. On a copy of t62.7 with a custom action at 6500 it fails, naming the action (`late-ca.ps1`, 1 package check failed). The README's Windows section now says a failed upgrade keeps the previous version working and asks a user whose next attempt is refused to report it, with the issues link.
- [x] T81 `SSMConnectKit/Sources/SSMConnectWorkflow/ConnectionStateMachine.swift`, `SSMConnectKit/Sources/SSMConnectWorkflow/WebForwardsStateMachine.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/ConnectionStateMachineTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/StateMachineTestDoubles.swift`, `SSMConnectKit/Tests/SSMConnectHelperTests/HelperCommandTests.swift` (the fixture keeps its desktop tunnel provider), `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - both state machines take an injected `AppQuitHandler` (default `.shared`); failing-first tests built through the package designated inits with a recording `WorkflowPlatform`, never `WorkflowPlatform.macOS`: a private quit handler's `runShutdown` with a connected desktop and active web forwards records the termination of the plugin's and the ssh's processes; a profile change during a connect, with an `AuthorizationSession` as the provider as on macOS and `apply` unchanged, ends the tunnel the connect started and returns to disconnected; Turn Off Web Forwards while they start ends the ssh handle; and a wake with a dead tunnel ends the original tunnel before the replacement starts, in the shared core and in the helper; done: each fails with its teardown removed and passes in `swift test --package-path SSMConnectKit` on the Mac, and the helper case also in swift:6.4.2-noble (AC-18)
  - Evidence: 2026-11-24. `ConnectionStateMachine` and `WebForwardsStateMachine` take an injected `AppQuitHandler` (default `.shared`). The new tests build both through their designated inits with `RecordingTermination`'s platform, never `WorkflowPlatform.macOS`. A private quit handler's `runShutdown` with the desktop connected records the plugin's PID, and with web forwards on records the ssh's PID. A profile change while the connect waits for readiness, with an `AuthorizationSession` over a signed-in provider and one shared profile value, as on macOS, ends the tunnel the connect started and returns to disconnected. Turn Off Web Forwards while the ssh start is in flight ends the handle that start returns. The dead-tunnel wake case now checks that the original tunnel was terminated, in `ConnectionStateMachineTests` and in the helper's `ParityCommandTests` (the fixture keeps its desktop tunnel provider). On MacBook-Pro, `swift test --package-path SSMConnectKit --filter 'ConnectionStateMachineTests|WebForwardsStateMachineTests'` passes 52 tests in 3 suites. With the teardowns removed (no `terminateChildProcess` in either quit path, no `terminate()` in either teardown), all five cases fail. In swift:6.4.2-noble the helper suite passes 56 tests, and the helper wake case fails with the teardown removed ("the dead tunnel's plugin was left running").
- [x] T82 `SSMConnectKit/Tests/SSMConnectHelperTests/HelperCommandTests.swift` - remove the race in `connectionFileRemoved`, whose 200 ms window starts at the Viewer launch request, before connect returns (R-46 F-02); done: the helper suite passes in swift:6.4.2-noble, alone and with another suite loading the host (AC-30)
  - Evidence: 2026-11-24, the test's window is now 2 s, which outlasts connect's return on a loaded host, and removal is awaited for up to 10 s; a comment says why. In swift:6.4.2-noble the helper suite passes 56 tests alone, and HelperCommandTests (19 tests) passes while the Fedora 43 image runs the full suite beside it; the test took 2.184 s.
- [x] T83 `.github/workflows/ci.yml`, `.github/workflows/preview.yml`, `.github/workflows/release.yml`, `.github/workflows/swift-portability.yml`, `gitversion.yml`, `scripts/release/`, `spikes/` - one `ci.yml` on every branch push and manual dispatch, one run at a time per ref as the shared example sets: the checks, then `vhco-pro/version-workflow` pinned to a released commit with the bundled GitVersion configuration, needing every check job (each job outside AC-31's publishing set), then the release, platform, latest-mark and WinGet submission jobs needing it and gated on its `tagged` output with its `tag` and `version`; `fail_job` fails its platform job on a prerelease's first attempt only; `preview.yml` copied from the shared example; `release.yml` folded into it, `swift-portability.yml`'s AWS client job and its helper job on Linux and Windows moved into it, a separate `macos-package` check job on a macOS runner running the full macOS package suite, and the file deleted with its spike job and the `spikes/` folders, and `gitversion.yml` removed; a check run by `scripts/release/test-release-assets.sh` verifies those `needs` and the gate; done: actionlint passes, `scripts/release/test-release-assets.sh` passes and its graph check fails on copies of `ci.yml` with a `needs` or the gate removed, a non-publishing job after the version job, a `--filter` on the `macos-package` job's `swift test --package-path SSMConnectKit`, or that job on a non-macOS runner, no workflow calls GitVersion or `gittools/actions` directly, no workflow under `.github/workflows` references `spikes/`, and `spikes/` no longer exists (AC-24, AC-31)
  - Evidence: 2026-11-24, before the change `scripts/release/check-ci-graph.py` on the old release.yml failed ("FAIL no version job", "FAIL no macos-package check job", exit 1). After it: `actionlint .github/workflows/*.yml` passes; `bash scripts/release/test-release-assets.sh` passes all 20 checks, including the graph check on ci.yml and its rejection of copies with `helper` removed from version's needs, `version` removed from macos's needs, linux's tagged gate removed, `always()` on the release job, a non-publishing job after version, a `--filter` on the macOS package suite and `macos-package` on ubuntu-24.04. `grep -rn 'gittools\|gitversion/execute\|gitversion/setup' .github/workflows` and `grep -rn 'spikes/' .github/workflows` find nothing, and `spikes/` no longer exists. ci.yml calls version-workflow at 46a1ac93 (v0.1.2) with no `config-file-path`, runs one at a time per ref (cancelling on branches only), and every publishing job gates on `needs.version.outputs.tagged == 'true'`; `fail_job` fails a platform job only on a prerelease's first attempt. The hosted runs are T85.
- [x] T84 `README.md`, `.github/workflows/codeql.yml`, `docs/specs/macos-trusted-distribution.spec.md`, `docs/specs/ssm-connect.spec.md` - the Releasing section and the build badge describe the same-workflow release, the `release:preview` label and Re-run failed jobs, only while no newer run of the branch is queued or running, instead of `test_tag`; the CodeQL header and the trusted-distribution spec name `ci.yml`; the earlier GitVersion decision notes that this release design replaced it; done: no line outside this document and Git history names `test_tag`, `release.yml` or `gitversion.yml` as current (AC-24, AC-31)
  - Evidence: 2026-11-24, the README's Releasing section and badge describe ci.yml, the `release:preview` label, Re-run failed jobs while no newer run of the branch is queued or running, and `fail_job` on a first attempt; the CodeQL header names the macOS release job in ci.yml; the trusted-distribution spec links ci.yml; the GitVersion ADR in ssm-connect.spec.md is marked superseded by this design. `git grep -n 'test_tag\|release\.yml\|gitversion\.yml'` outside this document finds only that superseded ADR's own lines.
- [x] T87 `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift` - the fake tunnel records when its start is entered, before its delay, and `stopWhileStartingEndsSSH` waits for that before calling `stop()`, instead of sleeping a fixed 100 ms; the fixed wait failed in CodeQL run 45459504042 on a hosted macOS runner, where the steps before the tunnel start took longer; done: with a step before the tunnel start (the public key push) delayed past 100 ms, the old fixed wait fails with no handle and the new wait passes, and the unfiltered macOS package suite passes in the `macos-package` check job on the hosted runner (AC-18, AC-31)
  - Evidence: 2026-11-24, on hosted macOS runners (the owner's Mac was unreachable). A scratch branch with the key push delayed 200 ms and the old fixed 100 ms wait (7c42d85, deleted afterwards) failed in CI run 45489497541's `macos-package` job: "Turning web forwards off while they start ends the ssh that start opens" recorded "(tunnel.handles → []).first → nil", and the run reported 385 tests in 48 suites failed with 1 issue. With the fake tunnel counting entered starts and the test waiting for one (6da1091), CI run 45489598354's `macos-package` job passed that test and all 385 tests in 48 suites.
- [x] T88 `packaging/linux/build-packages.sh`, `scripts/release/test-release-assets.sh` - the Linux package version maps every hyphen of a prerelease, not only the first, so a branch prerelease such as `0.8.0-feat-shared-swift-core.1` gives an RPM version rpmbuild accepts (the first becomes `~`, the rest `.`); CI run 45490913011 failed in rpmbuild with "Illegal char '-' (0x2d) in: Version: 0.8.0~feat-shared-swift-core.1"; done: a release check prints the package version for a stable version, a hyphen-free prerelease and a branch prerelease, requires only RPM-legal characters and a tilde before the prerelease, and fails on the first-hyphen-only mapping (AC-24)
  - Evidence: 2026-11-24, `bash scripts/release/test-release-assets.sh` with the new checks first failed ("FAIL a branch prerelease gives an RPM-legal version", 1 release check failed) while the stable and hyphen-free prerelease checks passed; with the prerelease's remaining hyphens mapped to dots every release check passes (`1.2.3`, `0.0.0~t28.7`, `0.8.0~feat.shared.swift.core.1`). In a Fedora 43 container, rpmbuild built a package with Version `0.8.0~feat.shared.swift.core.1` and refused `0.8.0~feat-shared-swift-core.1` with "Illegal char '-' (0x2d)". The Debian version keeps its `-1` revision. The hosted Linux job is T85.
- [x] T89 `.github/workflows/ci.yml` - pin `vhco-pro/version-workflow` v0.1.3, which takes michielvha/gitversion-tag-action v7.0.5: at v0.1.2 a second run at a labelled head that already had its prerelease tag tagged that commit again (run 45506876260 tagged v0.8.0-feat-shared-swift-core.3 beside .2 at 6ec3c81), because the bundled GitVersion configuration incremented a tagged branch head; done: actionlint and `scripts/release/test-release-assets.sh` pass, and in T85 a second run at an already tagged labelled head tags nothing (AC-31)
  - Evidence: 2026-11-25, ci.yml pins version-workflow c30d3b5 (v0.1.3, which pins gitversion-tag-action 43187db, v7.0.5); actionlint and `scripts/release/test-release-assets.sh` pass. With the label, run 45588343109 (7039406, attempt 2 after a Windows Swift setup timeout) tagged v0.8.0-feat-shared-swift-core.6; dispatch run 45599528915 at the same commit calculated 0.8.0-feat-shared-swift-core.6 again, logged "Tag v0.8.0-feat-shared-swift-core.6 already exists on remote. Skipping tagging.", and skipped every publishing job; no `.7` tag exists. At v0.1.2 the same step (run 45506876260) had tagged `.3` beside `.2`.
- [x] T90 `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/ConnectionStateMachineTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/WebForwardsStateMachineTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/CapabilityPreflightTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/Auth/AuthorizationSessionTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/Tunnel/EditorWorkspaceRecoveryTests.swift`, `SSMConnectKit/Tests/SSMConnectKitTests/Tunnel/EditorLeaseContinuationTests.swift` - the macOS suite's wait helpers wait up to 10 seconds and poll every 5 ms instead of yielding in a tight loop for 2 or 3 seconds, and `profileChangeDuringConnectEndsTunnel` delays the instance lookup 2.5 seconds; CI run 45585768768 failed that test on a hosted macOS runner at 2.38 s, when its 2-second wait for the tunnel start ran out; done: with the lookup delayed, the test fails with the old 2-second wait and passes with the new one on the Mac, and the unfiltered macOS package suite passes in the `macos-package` job on the hosted runner (AC-18, AC-31)
  - Evidence: 2026-11-25. On MacBook-Pro (`nice -n 15 swift test`, package copied from 7039406's tree): with the instance lookup delayed 2.5 s and the old 2-second wait, `profileChangeDuringConnectEndsTunnel` failed after 2.000 seconds ("Expectation failed: tunnel.issuedHandles.first"), as in hosted run 45585768768; with every wait helper at 10 seconds and 5 ms sleep polling it passed after 2.695 seconds, and the six affected suites passed (107 tests in 7 suites). On the hosted runner the unfiltered macOS package suite passed in CI run 45588343109's `macos-package` job (attempt 1, which lost only its Windows AWS client job to a Swift setup timeout).
- [x] T91 `scripts/release/check-ci-graph.py`, `scripts/release/test-release-assets.sh` - the graph check also fails when a check job or any of its steps sets `continue-on-error`, and accepts a publishing job's `if` only when it is the tagged expression alone or that expression joined with `&&` and no `||`; review R-56 F-01 found it passing copies of ci.yml with `continue-on-error` on a check job or the macOS suite's step and with a gate widened by `|| true`; done: those three copies fail the graph check, ci.yml passes it, and `scripts/release/test-release-assets.sh` passes (AC-31)
  - Evidence: 2026-11-25, the three new copies (`continue-on-error` on the aws-client job, on the macOS suite's step, and a winget gate with `|| true`) first passed the graph check ("3 release check(s) failed"); with the check reading `continue-on-error` on check jobs and their steps and accepting only the tagged gate alone or narrowed with `&&`, all 26 release checks pass, ci.yml included, and actionlint passes.
- [x] T92 `scripts/release/check-ci-graph.py`, `scripts/release/test-release-assets.sh` - the graph check also fails when the version job has an `if` or a `run` step of a check job has one, so neither an `always()` or `!failure()` on version nor an `if` that skips a check's test can let a commit be tagged without its checks; review R-57 F-01 found copies with `always()` and `!failure()` on version and `if: false` on the macOS suite's step passing; done: those copies and one with `if: false` on the AWS client test step fail the graph check, ci.yml passes it, and `scripts/release/test-release-assets.sh` passes (AC-31)
  - Evidence: 2026-11-25, the four new copies (`always()` and `!failure()` on version, `if: false` on the macOS suite's step and on the AWS client test step) first passed the graph check ("4 release check(s) failed"); with the check rejecting any `if` on the version job and on a check job's `run` step, all 30 release checks pass, ci.yml included, and actionlint passes.
- [x] T93 `scripts/release/check-ci-graph.py`, `scripts/release/test-release-assets.sh` - the graph check also fails when the workflow's `permissions` is anything but `contents: read`, or a check job sets a write permission or `write-all`, sets an `environment` or references `secrets.`, so no job before the tag can publish; by owner decision on review R-58 the check guards the job graph, the gates and the permissions, and what each test command does is guarded by code review, not by pinning its text; done: copies with workflow `contents: write`, a check job with `contents: write`, one with `environment: winget` and one reading `secrets.WINGET_TOKEN` fail the graph check, ci.yml passes it, and `scripts/release/test-release-assets.sh` passes (AC-31)
  - Evidence: 2026-11-25, the four new copies (workflow `contents: write`, `contents: write` and `environment: winget` on release-scripts, and a release-scripts step reading `secrets.WINGET_TOKEN`) first passed the graph check ("4 release check(s) failed"); with the permission, environment and secret rules all 34 release checks pass, ci.yml included, and actionlint passes.
- [x] T94 `scripts/release/check-ci-graph.py`, `scripts/release/test-release-assets.sh` - the graph check's secret rule matches the word `secrets` in a check job, not only `secrets.`, so the bracket form, `toJSON(secrets)` and `secrets: inherit` are rejected too; review R-59 F-01 found those three passing; done: copies with `secrets['WINGET_TOKEN']` and with a check job calling a reusable workflow with `secrets: inherit` fail the graph check, ci.yml passes it, and `scripts/release/test-release-assets.sh` passes (AC-31)
  - Evidence: 2026-11-25, the previous check-ci-graph.py accepted a release-scripts step reading `${{ secrets['WINGET_TOKEN'] }}` and a check job calling a reusable workflow with `secrets: inherit` (exit 0 for both); matching the word `secrets` rejects both, and all 36 release checks pass, ci.yml included, and actionlint passes.
- [x] T95 `scripts/release/check-ci-graph.py`, `scripts/release/test-release-assets.sh` - the graph check matches `secrets` in any letter case across the whole workflow except the six publishing jobs, workflow-level `env` included, and fails a check job that calls a reusable workflow, whose environment and secrets ci.yml cannot show; review R-60 F-01 found a workflow-level env, an uppercase `SECRETS` and a check job calling a workflow that uses the winget environment passing; the check reads only ci.yml, so a called workflow or action is guarded by code review; done: copies with a workflow-level env reading a secret, a step reading `SECRETS.WINGET_TOKEN` and a check job calling a local reusable workflow fail the graph check, ci.yml passes it, and `scripts/release/test-release-assets.sh` passes (AC-31)
  - Evidence: 2026-11-25, the three new copies (a workflow-level env reading `secrets.WINGET_TOKEN`, a release-scripts step reading `SECRETS.WINGET_TOKEN`, and a check job calling `./.github/workflows/preview.yml`) first passed the graph check ("3 release check(s) failed"); with the case-insensitive match across everything but the publishing jobs and the rule against check jobs that call a reusable workflow, all 39 release checks pass, ci.yml included, and actionlint passes.
- [x] T85 `docs/specs/cross-platform-client.spec.md` - create the `release:preview` label and prove the release on PR #41's branch: a run without the label pushes no tag; with the label one run tags a prerelease after its checks and publishes every platform's assets to a release that is not latest, and a later run at that head tags nothing; a `[skip ci]` commit on the labelled branch, then a dispatch with `fail_job=macos` at it, leaves the macOS asset missing while Windows and Linux publish, and Re-run failed jobs publishes the ZIP; done: AC-24 and AC-31 evidence lines naming the runs, commits, tags and assets (AC-24, AC-31)
  - Evidence: 2026-11-25, on PR #41's branch after creating the `release:preview` label: unlabelled run 45489598354 pushed no tag and skipped every publishing job; with the label, run 45495839464 (6ec3c81, attempt 2 after a lost macOS runner) tagged v0.8.0-feat-shared-swift-core.2 after its checks and published the ZIP, MSI, RPM and DEB with checksums (seven assets) to a prerelease that is not latest, v0.7.1 staying latest; a second run at an already tagged head tags nothing at version-workflow v0.1.3 (T89, run 45599528915). The `[skip ci]` commit eefaf59 started no run; dispatch run 45511732574 with `fail_job=macos` tagged v0.8.0-feat-shared-swift-core.4, failed the macOS job on request while the Windows and Linux jobs published six assets, and Re-run failed jobs (attempt 2) published the ZIP without rerunning Windows or Linux. Runs 45495839464 and 45588343109 also show a labelled run with a failed or cancelled check pushing no tag before its rerun.
  - Progress: 2026-11-25. Unlabelled push run 45489598354 (6da1091) passed its checks, calculated 0.8.0-feat-shared-swift-core.1 in dry run and skipped every publishing job. With the label, run 45490913011 tagged v0.8.0-feat-shared-swift-core.1 and published the ZIP and the MSI; its Linux job failed in rpmbuild (T88). Push run 45495839464 (6ec3c81) lost its macOS check to runner capacity, so nothing was tagged; Re-run failed jobs (attempt 2) tagged v0.8.0-feat-shared-swift-core.2 and published all seven assets, not latest (v0.7.1 stays latest). A dispatch at the same head (run 45506876260) tagged v0.8.0-feat-shared-swift-core.3 and published again: the bundled GitVersion configuration increments a prerelease at an already tagged branch commit (locally, GitVersion 6.8.0 gives 0.7.1 again at main's tagged head but feat-x.2 at a branch head tagged feat-x.1).
- [x] T86 `docs/specs/cross-platform-client.spec.md` - once the owner reconfirms the residuals on #40, restore each criterion's evidence line and `Residual: #40` from before this revision (they stay in Git), updating AC-24's from T83 to T85, adding AC-31's from T83, T85 and T87, and noting T87's hosted pass with AC-18's restored evidence; done: every criterion carries its evidence again, each residual the owner reconfirmed, and lint passes (AC-11 to AC-31)
  - Evidence: 2026-11-25, after the owner reconfirmed the residuals on #40: AC-11 to AC-30 (19 criteria) carry their evidence lines from 390d9e0 and `Residual: #40` again; AC-24's evidence leads with the ci.yml runs of T85 and keeps the earlier release.yml findings, AC-18's notes T87 and T90, and AC-31 is ticked with its own evidence. #40's AC-24 item now lists the Homebrew sync and installs, WinGet installs after a rerun and WinGet submission, and platform jobs finishing together. `vh-adlc lint` passes.
- [x] T66 `docs/specs/cross-platform-client.spec.md` - exercise Retry Authorization (with SSO unreachable) and Set Up a Workstation (with no profiles, the owner's profile restored afterwards) natively on w11-sandbox, Fedora 43 and Ubuntu 24.04; done: an AC-29 evidence line per platform (AC-29)
  - Evidence: 2026-11-24, natively on each platform with the owner's profile. Retry Authorization: HTTPS for the helper went through a local listener that counts and closes each connection (on Linux set in the systemd user manager's environment, since the helper runs in its own unit, and removed afterwards; on Windows in the shell's environment, which the helper inherits). Connect then ended in error with the SSO request refused, and the tray offered Retry Authorization (enabled). Pressing it made one more SSO attempt and left it offered: Fedora 43 t62.8, 2 to 3 connections, the Show Log window naming the refused connection; Ubuntu 24.04 t62.8, 1 to 4; w11-sandbox t62.7, 1 to 2 (`t66-win.ps1` through `ui-parity.ps1` by automation id). Set Up a Workstation: with the app stopped, the settings file was backed up and its profile list emptied. On restart the tray offered only Set Up a Workstation, Restore Editor Setup and the general items, and the item opened the SSM Connect Settings window. The app was stopped again and the file restored byte for byte: Fedora hash 73ebcc53 before and after, profile A0B52921; Ubuntu 28861dc0, profile B7C55C74; Windows 0EB4FD68, profile 8E665902, unchanged after the app restarted.
- [x] T67 `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - a failing helper test that Restore Browser Settings and Apply Browser Setup on Windows and Linux refuse with a message naming the browser capability and change no configuration; done: it fails for Restore Browser Settings, which succeeds today (AC-25, AC-29)
  - Evidence: 2026-11-24, `swift test --filter ParityCommandTests` in swift:6.4.2-noble: the new test fails at its Restore Browser Settings step, which completes instead of refusing, while Apply Browser Setup already refuses with `browserUnavailable` naming Zen; the other seven parity tests pass.
- [x] T68 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift`, `SSMConnectKit/Sources/SSMConnectHelperCore/ShellRequests.swift` - refuse Restore Browser Settings like Apply Browser Setup until #38; done: T67 and the helper suites pass in swift:6.4.2-noble and on w11-sandbox (AC-25, AC-29)
  - Evidence: 2026-11-24, Restore Browser Settings now refuses with `browserUnavailable` naming Zen, as Apply Browser Setup does, and no longer reaches the shell's empty restore. `swift test` passes every suite in swift:6.4.2-noble (helper 51, workflow 19, AWS 33, Linux 14) and on w11-sandbox (`kittest.ps1`: helper 48, workflow 19, AWS 33, Windows 9), T67 among them.
- [x] T69 `linux/tests/shell_test.cpp` - Qt interaction tests that type into each editor text field, change each picker and toggle, save, and check the values in the saveProfile payload and after reload; done: they pass, and fail with an `onEditingFinished` or `onActivated` handler removed (AC-29)
  - Evidence: 2026-11-24, `editorFieldsPickersAndTogglesReachTheSavedProfile` in `linux/tests/shell_test.cpp` types a new value into each of the 21 editor text fields key by key and finishes each with Return, changes the mode, browser and browser mode pickers with the arrow keys, flips Open DCV Viewer automatically and native VS Code access with Space, presses Save through its accessible action, checks every value in the saveProfile payload, and reopens the editor with that profile to check each field shows its value. It failed first on a real defect: the local forward fields never reached the draft, because inside a TextField `update(...)` named the item's own `update()`, which ignores arguments; renamed to `setForward`, the test passes on Fedora's Qt (`scripts/linux/shell-tests.sh`: 13, 9, 14 and 7) and Ubuntu's Qt 6.4 (shell_test 14). With the display name's `onEditingFinished` removed it fails on the name, and with the browser picker's `onActivated` removed it fails on the browser.
- [x] T70 `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - failing helper tests: `systemWake` with a connected desktop whose tunnel stops answering reconnects it, and with a healthy one changes nothing; done: they fail because the helper has no `systemWake` command (AC-18)
  - Evidence: 2026-11-24, `swift test` in swift:6.4.2-noble: both new tests fail because `systemWake` is not a helper command (its result is not completed), so the dead-tunnel case never reconnects or logs the wake line; every other suite passes. The fixture's readiness double can now be switched off to simulate a tunnel that stopped answering.
- [x] T71 `SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift` - the `systemWake` command running `ConnectionStateMachine.handleSystemWake`; done: T70 and the helper suites pass in swift:6.4.2-noble and on w11-sandbox (AC-18)
  - Evidence: 2026-11-24, `systemWake` runs on the desktop workflow and calls `ConnectionStateMachine.handleSystemWake`; the command-table test lists it beside the inventory as a shell event. `swift test` passes every suite in swift:6.4.2-noble (helper 53) and on w11-sandbox (`kittest.ps1`, helper 50), T70's two tests among them: the dead tunnel reconnects once with the wake line logged, and a healthy one is left alone.
- [x] T72 `windows/tests/SSMConnect.App.Tests/ShellDriveThroughTests.cs` - a failing test that a resume event sends one `systemWake` command; done: it fails on w11-sandbox (AC-18)
  - Evidence: 2026-11-24, w11-sandbox, `dotnet test windows/tests/SSMConnect.App.Tests` with `ShellController.PowerModeChanged` as an empty stub: `AResumeFromSleepSendsOneSystemWake` fails with "condition not reached" (no `systemWake` within 10 s of a resume event); the other 43 tests pass.
- [x] T73 `windows/src/SSMConnect.App/` - send `systemWake` on `SystemEvents.PowerModeChanged` with `PowerModes.Resume`; done: T72 and the Windows suite pass on w11-sandbox (AC-18)
  - Evidence: 2026-11-24, `ShellController.PowerModeChanged` sends `systemWake` quietly (no error shown) on `PowerModes.Resume` to a ready helper and ignores other modes; `App` subscribes to `SystemEvents.PowerModeChanged` and detaches in `StopHelper`. `dotnet test` on w11-sandbox passes all 44 tests, T72's among them: a suspend sends nothing and a resume sends exactly one `systemWake`.
- [x] T74 `linux/tests/shell_test.cpp` - a failing test that a fake logind's `PrepareForSleep(false)` sends one `systemWake` command; done: it fails in `scripts/linux/shell-tests.sh` (AC-18)
  - Evidence: 2026-11-24, `scripts/linux/shell-tests.sh` (Fedora 43, Qt 6.10.3) with a stub `SleepWatcher` that subscribes to nothing: `aResumeFromSleepSendsOneSystemWake`, which sends `PrepareForSleep(true)` and then `(false)` from a fake logind registered on the session bus, fails with "Actual (wakes()): 0, Expected (1): 1"; every other test passes.
- [x] T75 `linux/src/` - send `systemWake` on logind's `PrepareForSleep(false)`; done: T74 and the Linux suites pass on Fedora's and Ubuntu's Qt (AC-18)
  - Evidence: 2026-11-24, `SleepWatcher` subscribes to `org.freedesktop.login1.Manager.PrepareForSleep` on the system bus and reports the `false` signal; `main.cpp` connects it to `ShellController::systemResumed`, which sends `systemWake` quietly to a ready helper. `scripts/linux/shell-tests.sh` passes on Fedora's Qt 6.10.3 (helper host 13, containment 9, shell 15, parity 7), and `shell_test` passes 15/15 on Ubuntu's Qt 6.4.2 in the `ssm-connect-shell:noble` image with the host's session bus mounted. Going to sleep sends nothing and waking sends exactly one `systemWake`. The test skips without a session bus, as in the package build's containers, where the t62.8 build passed.
- [x] T76 `SSMConnectKit/Tests/SSMConnectHelperTests/ParityCommandTests.swift` - helper tests with fake services for web forwards and the editor after a sleep: an SSH process exit reconnects web forwards with a fresh key with Reconnect automatically on and stops them with an error with it off, and a recovery request for an expired editor lease starts recovery and ends with the editor active; done: they pass in swift:6.4.2-noble and on w11-sandbox, each also seen failing with its recovery path disabled (AC-18)
  - Evidence: 2026-11-24, three helper tests with fake services: when an SSH process exit ends the web forwards, Reconnect automatically on brings them back with a second SSH process on a fresh key (the first key removed) and Reconnect off leaves them in Error with a message and no second process; a recovery request written for an expired editor lease starts recovery (seen running) and ends with the editor active and no error. They pass in swift:6.4.2-noble (`scripts/linux/test-in-containers.sh`, now mounting the whole repository so the parity inventory under contracts/ is found: 122 tests in 14 suites) and on w11-sandbox (`swift test --package-path SSMConnectKit`, helper suite 53). With the web forwards' reconnect replaced by a stop and the editor's `beginPreparation(recovering: true)` removed, all three fail.
## Open Questions

None.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-11-17 | R-1 | spec | `c2507b1` | gpt-6.1-sol | procedural | No blocking findings; four should-fix and one nit |
| 2026-11-17 | R-2 | spec | `3040421` | gpt-6.1-sol | procedural | No blocking findings; six should-fix |
| 2026-11-17 | R-3 | spec | `4c4051c` | gpt-6.1-sol | procedural | One blocking (missing-Viewer conflict) and four should-fix |
| 2026-11-17 | R-4 | spec | `70c8856` | gpt-6.1-sol | procedural | One blocking (Windows job cleanup on helper exit) and four should-fix |
| 2026-11-17 | R-5 | spec | `4c1906f` | gpt-6.1-sol | procedural | No blocking findings; three should-fix and one nit |
| 2026-11-17 | R-6 | spec | `828865e` | gpt-6.1-sol | procedural | One blocking (rpm/deb failure recovery overstated) and one nit |
| 2026-11-17 | R-7 | spec | `3b57fd0` | gpt-6.1-sol | procedural | No blocking findings; one should-fix |
| 2026-11-17 | R-8 | spec | `0936c83` | gpt-6.1-sol | procedural | NO FINDINGS |
| 2026-11-17 | R-8 | spec | `0936c83` | n/a | n/a | accepted by owner |
| 2026-11-17 | R-9 | spec | `457a178` | gpt-6.1-sol | procedural | One blocking (task list still targets the SDK) and one should-fix |
| 2026-11-17 | R-10 | spec | `a08d414` | gpt-6.1-sol | procedural | No blocking findings; three should-fix |
| 2026-11-17 | R-11 | spec | `5d97336` | gpt-6.1-sol | procedural | No blocking findings; two should-fix |
| 2026-11-17 | R-12 | spec | `a3da4a4` | gpt-6.1-sol | procedural | No blocking findings; three should-fix |
| 2026-11-17 | R-13 | spec | `d64f65e` | gpt-6.1-sol | procedural | No blocking findings; three should-fix |
| 2026-11-17 | R-14 | spec | `f5f70ba` | gpt-6.1-sol | procedural | One blocking (STS endpoint in China) and two should-fix |
| 2026-11-17 | R-15 | spec | `854a1ac` | gpt-6.1-sol | procedural | One blocking (AC-28 STS equality versus China) and two should-fix |
| 2026-11-17 | R-16 | spec | `0cedaa8` | gpt-6.1-sol | procedural | No blocking findings; four should-fix |
| 2026-11-18 | R-17 | spec | `5b63311` | gpt-6.1-sol | procedural | No blocking findings; two should-fix |
| 2026-11-18 | R-18 | spec | `0ffb4ce` | gpt-6.1-sol | procedural | One blocking (partial-upgrade scenario versus the persistent helper) and two should-fix |
| 2026-11-18 | R-19 | spec | `c7c2163` | gpt-6.1-sol | procedural | No blocking findings; two should-fix |
| 2026-11-18 | R-20 | spec | `654c59e` | gpt-6.1-sol | procedural | NO FINDINGS |
| 2026-11-18 | R-20 | spec | `654c59e` | n/a | n/a | accepted by owner |
| 2026-11-21 | R-21 | spec | `9f2969f` | gpt-6.1-sol | procedural | No blocking findings; three should-fix |
| 2026-11-21 | R-22 | spec | `8d04477` | gpt-6.1-sol | procedural | No blocking findings; three should-fix |
| 2026-11-21 | R-23 | spec | `da7d96c` | gpt-6.1-sol | procedural | No blocking findings; two should-fix and one nit |
| 2026-11-21 | R-24 | spec | `b079c3b` | gpt-6.1-sol | procedural | No blocking findings; one should-fix |
| 2026-11-21 | R-25 | spec | `e74903d` | gpt-6.1-sol | procedural | NO FINDINGS |
| 2026-11-21 | R-25 | spec | `e74903d` | n/a | n/a | accepted by owner |
| 2026-11-22 | R-26 | spec | `a44b14c` | gpt-6.1-sol | procedural | No blocking findings; four should-fix |
| 2026-11-23 | R-27 | spec | `0a7fe89` | gpt-6.1-sol | procedural | No blocking findings; one should-fix and one nit |
| 2026-11-23 | R-28 | spec | `2cc723c` | gpt-6.1-sol | procedural | No blocking findings; two should-fix |
| 2026-11-23 | R-29 | spec | `3bf2897` | gpt-6.1-sol | procedural | No blocking findings; one should-fix (a first pass at this commit could not read the conventions and returned no usable records) |
| 2026-11-23 | R-30 | spec | `3c84f9a` | gpt-6.1-sol | procedural | NO FINDINGS |
| 2026-11-23 | R-30 | spec | `3c84f9a` | n/a | n/a | accepted by owner |
| 2026-11-23 | R-31 | spec | `dd210d5` | gpt-6.1-sol | procedural | One blocking (GetSecretValue exemption missing from the AC-28 proof), three should-fix and two nits |
| 2026-11-23 | R-32 | spec | `a911131` | gpt-6.1-sol | procedural | One blocking (single-user desktop proof needs a workstation) and three should-fix |
| 2026-11-24 | R-33 | spec | `4aefc9d` | gpt-6.1-sol | procedural | No blocking findings; two should-fix |
| 2026-11-24 | R-34 | spec | `906e714` | gpt-6.1-sol | procedural | No blocking findings; one should-fix and one nit |
| 2026-11-24 | R-35 | spec | `549cbc2` | gpt-6.1-sol | procedural | NO FINDINGS (a first pass at this commit could not run commands to read the conventions and was discarded) |
| 2026-11-24 | R-35 | spec | `549cbc2` | n/a | n/a | accepted by owner |
| 2026-11-24 | R-36 | spec | `5cdd5c1` | gpt-6.1-sol | procedural | No blocking findings; one should-fix (an earlier pass at `a370ace` stayed pending because the owning worktree changed during it; its two findings went to the owner, whose answers `5cdd5c1` applies) |
| 2026-11-24 | R-37 | spec | `69da261` | gpt-6.1-sol | procedural | No blocking findings; one should-fix |
| 2026-11-24 | R-38 | spec | `9f19db0` | gpt-6.1-sol | procedural | No blocking or should-fix findings; one nit |
| 2026-11-24 | R-38 | spec | `9f19db0` | n/a | n/a | accepted by owner |
| 2026-11-24 | R-39 | spec | `f3874b8` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and two nits (the owner routed this review to a Claude reviewer while the Codex route is out of usage; two Codex passes at this commit failed on the usage limit and returned nothing) |
| 2026-11-24 | R-40 | spec | `dce39cb` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and two nits (Claude reviewer, owner's routing; a pass started at `e86e26b` was stopped before it returned, as `dce39cb` corrected the macOS step) |
| 2026-11-24 | R-41 | spec | `f467d4f` | claude-opus-5-5 | procedural | No blocking findings; four should-fix and one nit (Claude reviewer, owner's routing) |
| 2026-11-24 | R-42 | spec | `81341b5` | claude-opus-5-5 | procedural | No blocking findings; one should-fix and one nit (Claude reviewer, owner's routing) |
| 2026-11-24 | R-43 | spec | `5aa1048` | claude-opus-5-5 | procedural | No blocking or should-fix findings; two nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-43 | spec | `5aa1048` | n/a | n/a | accepted by owner |
| 2026-11-24 | R-44 | implementation | `3ed75d1` | claude-opus-5-5 | procedural | One blocking (unexecuted Test Plan steps with no task or residual), one should-fix and two nits; no criterion met (Claude reviewer on a Linux-only host, owner's routing) |
| 2026-11-24 | R-45 | implementation | `312164a` | claude-opus-5-5 | procedural | No blocking findings; one should-fix and two nits; every criterion residualised on #40 (Claude reviewer on a Linux-only host, owner's routing) |
| 2026-11-24 | R-46 | implementation | `32acbbb` | claude-opus-5-5 | procedural | No blocking findings; two should-fix (Claude reviewer on a Linux-only host, owner's routing) |
| 2026-11-24 | R-47 | implementation | `3da82a3` | claude-opus-5-5 | procedural | No findings; every criterion residualised on #40 (Claude reviewer on a Linux-only host, owner's routing) |
| 2026-11-24 | R-48 | spec | `0e2e2ab` | claude-opus-5-5 | procedural | One blocking (`fail_job` reruns fail again), six should-fix and four nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-49 | spec | `0310307` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and three nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-50 | spec | `4ffc162` | claude-opus-5-5 | procedural | No blocking findings; one should-fix and three nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-51 | spec | `ef4840b` | claude-opus-5-5 | procedural | No blocking findings; one should-fix (a judgement for the owner) and two nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-52 | spec | `350c27e` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and two nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-53 | spec | `4fcef8b` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and two nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-54 | spec | `bfd7b03` | claude-opus-5-5 | procedural | No blocking findings; two should-fix and two nits (Claude reviewer, owner's routing) |
| 2026-11-24 | R-55 | spec | `6000fc2` | claude-opus-5-5 | procedural | No blocking or should-fix findings; one nit (Claude reviewer, owner's routing) |
| 2026-11-24 | R-55 | spec | `6000fc2` | n/a | n/a | accepted by owner |
| 2026-11-25 | R-56 | implementation | `7cbe865` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; one should-fix (the graph check misses continue-on-error and a widened gate) and three nits (Claude reviewer, owner's routing) |
| 2026-11-25 | R-57 | implementation | `265b8ee` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; one should-fix (the graph check misses the version job's if and a check step's if) and two nits (Claude reviewer, owner's routing) |
| 2026-11-25 | R-58 | implementation | `f37072a` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; two should-fix (the graph check accepts a masked or replaced test command, and a check job granted write access) (Claude reviewer, owner's routing) |
| 2026-11-25 | R-59 | implementation | `2e8261b` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; one should-fix (the secret rule matches only `secrets.`) (Claude reviewer, owner's routing) |
| 2026-11-25 | R-60 | implementation | `9e2e601` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; one should-fix (a secret can still reach a check job through workflow env, an uppercase SECRETS or a called workflow) (Claude reviewer, owner's routing) |
| 2026-11-25 | R-61 | implementation | `11ad57a` | claude-opus-5-5 | procedural | AC-31 met; AC-11 to AC-30 residualised on #40; two nits (Claude reviewer, owner's routing) |
| 2026-12-04 | R-62 | spec | `c701a5b` | gpt-6.1-sol | procedural | One blocking finding on the documented browser version policy and three nits |
| 2026-12-04 | R-63 | spec | `5123f4c` | gpt-6.1-sol | procedural | One blocking finding on the plugin credential handoff and one should-fix on concurrent settings writes |
| 2026-12-04 | R-64 | spec | `02664d2` | gpt-6.1-sol | procedural | Blocking findings on lifecycle state and attached-file permissions. One should-fix and one nit |
| 2026-12-04 | R-65 | implementation | `968df6f` | gpt-6.1-sol | procedural | AC-14 not met. Nineteen criteria unverified. Blocking findings on attached-file permissions and the changed spec. |
| 2026-12-05 | R-66 | implementation | `7ffb1f0` | gpt-6.1-sol | procedural | Two blocking findings on Linux helper containment and cleanup. |
| 2026-12-05 | R-67 | implementation | `54049c2` | gpt-6.1-sol | procedural | Blocking findings on Windows helper retry and Linux helper checks before launch. One should-fix on Windows startup errors. |

### R-1

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Design / One implementation, several shells; Design / Integration and feasibility; Design / Behavior, identity and local state; Acceptance Criteria / AC-11, AC-15, AC-18; Test Plan / AC-11, AC-15, AC-18, AC-23; Open Questions / Q1
EVIDENCE: The new bridge promises ordered events, cancellation and shutdown, but defines no outcome for concurrent commands, late completion after cancellation, or retry after an uncertain result. For the helper option, an SSM session could start before the reply is lost; replay could then create another session. Existing authorization code rejects stale completions using a generation counter at SSMConnectKit/Sources/SSMConnectKit/Auth/AuthorizationSession.swift:197-226, but the document does not extend that protection across the new boundary. Q1 chooses the integration mechanism without deciding these semantics.
PROPOSAL: Extend Q1 with the command correlation, cancellation and recovery policy for the selected bridge, including replay and obsolete-session rejection where applicable. Add tests for concurrent commands, lost replies and late completions with explicit expected effects.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Scope / profile compatibility and recovery; Design / Behavior, identity and local state; Design / Migration, performance and release boundaries; Acceptance Criteria / AC-14, AC-16, AC-17, AC-20; Test Plan / AC-14, AC-16, AC-17, AC-20, AC-21
EVIDENCE: Design requires preserving profiles and local integration metadata with a working macOS rollback point. AC-14 tests portable fixtures and current stores; AC-20 tests the current suite and native flows; the only explicit upgrade test, AC-21, covers Windows/Linux candidates. None establishes macOS persisted-state compatibility through upgrade and rollback. Existing state includes separate profile, attachment and document keys at SSMConnectKit/Sources/SSMConnectKit/Services/ProfileStore.swift:21-25 and versioned editor recovery intent at Services/EditorRecoveryStore.swift:35-39. Portable-profile round trips do not establish compatibility for those stores.
PROPOSAL: Add an isolated previous-release to refactored-release to recorded-rollback scenario using representative persisted profiles, attachments and integration metadata. State the expected identity, consent, restore and conflict behavior at each step.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design / Behavior, identity and local state, unsupported-capability refusal; Acceptance Criteria / AC-12, AC-13, AC-16, AC-17, AC-21, AC-23; Test Plan / corresponding rows
EVIDENCE: Design requires unsupported required capabilities to refuse before AWS or local setup effects and prohibits silently changing connection mode. No criterion explicitly establishes this cross-platform preflight invariant. AC-13 checks unwanted DCV operations during working headless flows, while AC-16 checks policy and ownership refusal without asserting that AWS calls, process launches and configuration writes remained absent. A client could start EC2 or write integration state before reporting an unsupported adapter and still satisfy those checks.
PROPOSAL: Add a criterion and negative native scenarios for unavailable or unsupported required capabilities. Assert actionable refusal, unchanged connection mode and zero AWS or local setup effects before refusal.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, retained Windows installer work; Scope / independently releasable artifacts; Design / Preservation and selective reuse, packaging row; Design / Migration, performance and release boundaries; Acceptance Criteria / AC-21, AC-24; Test Plan / AC-21, AC-24; Open Questions / Q2
EVIDENCE: Windows/Linux delivery is described only as needing native build/test/package paths. Artifact formats, installation scope, signing requirements and publication channels remain unspecified, and Q2 asks about OS/CPU/desktop coverage. The cited two-core predecessor at 2aa079d explicitly required a signed Windows installer and WinGet publication; this revision removes those requirements without identifying their replacement as an owner decision. The pinned conventions/delivery.md / Feature delivery requires naming affected artifacts and their build and publication paths.
PROPOSAL: Raise an owner question covering Windows/Linux packaging and distribution, explicitly deciding whether the earlier Windows delivery requirements remain. Fold the answers into named artifacts, build/publication paths and installation checks before acceptance.

FINDING: F-05
KIND: factual
SEVERITY: nit
WHERE: Design / Integration and feasibility, credential-free spike description
EVIDENCE: The document says the spike exercises the helper over private stdin/stdout pipes. spikes/swift-portability/run.sh:29-31 instead redirects stdin from requests.jsonl and stdout/stderr into regular files. The observed check establishes batch command processing rather than interactive pipe behavior.
PROPOSAL: Describe the spike as using redirected stdin/stdout files. Retain its existing limitation that production IPC remains unverified.

### R-2

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Integration and feasibility, command-delivery rules; Design / Behavior, identity and local state, independent actions and stable identities; Acceptance Criteria / AC-13, AC-15, AC-27; Test Plan / AC-13, AC-15, AC-27
EVIDENCE: Lines 255-263 attach a generation to commands but specify rejection only when a completion arrives. They do not define admission of an already obsolete command, generation changes during an outstanding AWS operation, or whether generations belong to individual workflows or the whole helper. An obsolete queued command could start an SSM session before its completion is discarded. Conversely, one global cancellation generation could invalidate an independent healthy workflow. The AC-27 proof checks discarded completions without checking obsolete commands before their effects. These gaps remain in the command-delivery rules addressing R-1 F-01.
PROPOSAL: Define generation scope, invalidation triggers, rejection before side effects and cleanup of effects already underway. Add scenarios for an obsolete queued command and cancellation of one workflow while another remains active; raise unresolved policy choices as Open Questions.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lost-reply recovery; Design / Integration and feasibility, terminal results, reconnection and helper crashes; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27; Sources / Q6
EVIDENCE: Lines 255-269 require exactly one terminal result per command, prohibit replay and recover lost replies through a state snapshot. They do not say whether snapshots retain command IDs and pending outcomes, who resolves a command when its helper dies, or what happens when AWS accepted an operation whose response was never received. A snapshot taken while StartSession is still pending cannot establish its final outcome. The AC-27 dropped-reply scenario checks the StartSession count but does not establish a terminal result for that command. This affects the new recovery policy addressing R-1 F-01.
PROPOSAL: Define how pending and uncertain outcomes appear after reconnection or helper replacement, including terminal-result ownership and treatment of later replies. Test a dropped reply before completion and a crash after AWS accepts an operation but before its response reaches the helper.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Integration and feasibility, endpoint/process ownership, version negotiation and crash cleanup; Design / Migration, performance and release boundaries; Acceptance Criteria / AC-18, AC-21, AC-24, AC-27; Test Plan / AC-18, AC-21, AC-24, AC-27
EVIDENCE: Lines 248-249 say the protocol defines ownership and version negotiation, but give no behavior for simultaneous shell launches, a shell crash while its helper survives, or an upgrade encountering an older live helper. The user SID ACL and socket-directory permissions restrict access but do not select the legitimate helper or prevent competing helpers. The tests cover killing a helper and upgrading packages separately, without checking these ownership and mixed-version cases. Implementers could choose materially different behavior, including duplicate active cores or replacement of a helper still serving another shell.
PROPOSAL: Decide helper instance scope, concurrent-start arbitration, shell-loss behavior and incompatible-version handling during upgrade or rollback. Add native scenarios proving those decisions without taking over another live owner's processes or endpoint.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, performance budgets; Design / Migration, performance and release boundaries, baseline measurement; Acceptance Criteria / AC-22; Test Plan / AC-22; Tasks / first performance-baseline task; Sources / Q4
EVIDENCE: Lines 374-379 and the AC-22 row specify ratios and repeated measurements, but leave process accounting, measurement intervals and the statistic used for comparison undefined. Windows and Linux divide the client between a shell and a Swift helper, while macOS runs the core in-process. Measuring only shell RSS or CPU could satisfy the budget while excluding most core resource use. Different sample summaries and hardware selections could also produce different verdicts under the same stated workload.
PROPOSAL: Retain the accepted ratios and define the measured process set, hardware conditions, readiness boundaries, sampling intervals, repetition count and comparison statistic before collecting the baseline. Apply the same accounting to every client and record these conditions with the results.

FINDING: F-05
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, same application on each platform; Scope / retained macOS behavior and Windows/Linux interfaces; Design / Behavior, identity and local state, browser preservation and unavailable capabilities; Acceptance Criteria / AC-16, AC-23, AC-25; Test Plan / AC-16, AC-23, AC-25
EVIDENCE: The desktop matrix is explicit, but the required Windows/Linux browser product-by-mode matrix is not. AC-16 tests only combinations declared supported, while AC-25 permits refusal of unavailable capabilities. Consequently, those proofs do not distinguish a missing browser installation from an omitted browser adapter. The current implementation explicitly supports Chrome Separate Browser and both Zen modes at Services/BrowserBootstrap.swift:33-38; browser-bootstrap.spec.md:334-338 records that matrix. Two implementers could preserve different subsets on the new platforms and both run every declared combination.
PROPOSAL: Specify the minimum browser modes and products required on each new platform, with a version-selection rule and native proof for each required combination. Keep prerequisite refusal distinct from a scope decision to omit a required integration.

FINDING: F-06
KIND: factual
SEVERITY: should-fix
WHERE: Scope / macOS upgrade and rollback; Design / Migration, performance and release boundaries, persisted-state compatibility; Acceptance Criteria / AC-26; Test Plan / AC-26
EVIDENCE: AC-26 covers profiles, attachments, editor recovery intent and integration metadata through rollback. Its new proof addressing R-1 F-02 seeds all these from the old release but requires only one unspecified change before reinstalling it. That can verify old-state reading while leaving refactored writers untested. Editor recovery has its own writer at Services/EditorRecoveryStore.swift:50-59 and 74-77; browser routing and ownership records are written separately at Services/BrowserBootstrap.swift:230-256. An incompatible writer in either path could escape a scenario whose one change updates a profile.
PROPOSAL: Require the refactored build to create or update representative state through every persisted-state writer covered by AC-26 before rollback. Verify that the previous release can consume each resulting artifact with the required identity, consent, conflict and restore behavior.

### R-3

FINDING: F-01
KIND: judgement
SEVERITY: blocking
WHERE: Context / Owner summary and Existing workflow and baseline; Scope / preserved macOS behavior; Design / Behavior, identity and local state, capability preflight; Acceptance Criteria / AC-20, AC-25; Test Plan / AC-20, AC-25
EVIDENCE: AGENTS.md:27-28 requires preserving existing macOS behavior. ConnectionStateMachine.swift:489-502 treats missing DCV Viewer as a warning after establishing the tunnel. ConnectionStateMachineTests.swift:342-352 explicitly requires that connection to remain connected, and ssm-connect.spec.md:335 documents the same behavior. AC-25 and its proof instead require refusal before any AWS call when DCV Viewer is missing. Preserving the current suite under AC-20 and applying AC-25 to that case require incompatible outcomes.
PROPOSAL: Distinguish required capabilities from optional integrations so the preflight rule preserves the existing missing-Viewer behavior. If changing that behavior is intended, raise an owner Open Question covering the behavioral change and the conflicting repository instruction before revising either.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper recovery; Design / Integration and feasibility, command-delivery rules; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27; Sources / Q6, Q8
EVIDENCE: The revision addressing R-2 F-02 replaces snapshot recovery with a fresh helper that reaps leftover SSM sessions. It still gives no recovery path when AWS accepts StartSession but the helper dies before receiving its response. SSMService.swift:60-84 obtains the session ID only from that response; SSMClients.swift:7-10 exposes no session reconciliation or termination operation. ConnectionStateMachine.swift:728-735 only terminates a known local handle. The cited macOS behavior therefore supplies no recovery mechanism for this case. AWS also requires a session ID for [TerminateSession](https://docs.aws.amazon.com/systems-manager/latest/APIReference/API_TerminateSession.html).
PROPOSAL: Raise the uncertain-session recovery policy as an Open Question, including ownership identification, required permissions and cleanup failure. Define and test recovery after AWS acceptance but before receipt of the session ID, without replaying StartSession or affecting another live client's sessions.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper lifetime; Design / Integration and feasibility, process containment and startup cleanup; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27; Sources / Q8
EVIDENCE: The R-2 revision specifies a Linux parent-death signal for ending the helper with its shell. That does not contain the helper's descendants. An isolated native prctl check in this review reported signal 15 in the helper and 0 in its forked descendant, matching the [Linux manual](https://man7.org/linux/man-pages/man2/PR_SET_PDEATHSIG.2const.html). If the shell is killed, both shell and helper can disappear while an owned plugin or SSH process survives. Startup cleanup cannot resolve that path until another launch, and the document defines no containment mechanism that remains effective without a restart.
PROPOSAL: Define Linux containment for owned descendants when the shell and helper cannot execute cleanup. Add a native scenario that kills the shell during active transport, starts no replacement client, and verifies that unintended owned descendants terminate while unrelated processes remain untouched.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper failure recovery; Design / Integration and feasibility, handshake and command-delivery rules; Acceptance Criteria / AC-27; Test Plan / AC-27
EVIDENCE: The R-2 revision requires starting a fresh helper whenever the helper exits, but defines no outcome when the replacement repeatedly exits, refuses its handshake or remains alive without completing the handshake or an admitted command. An implementation could restart indefinitely; another could stop after one failure; another could leave commands pending indefinitely. AC-27 tests one successful replacement and a mismatched-build refusal, without establishing the resulting shell state or bounding recovery.
PROPOSAL: Decide bounded restart and unresponsive-helper behavior, including the visible failure state and how the user retries. Add scenarios for repeated startup failure, handshake timeout and a stalled admitted command, preserving the no-replay rule.

FINDING: F-05
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, performance budgets; Design / Migration, performance and release boundaries, measurement procedure; Acceptance Criteria / AC-22; Test Plan / AC-22; Tasks / performance baseline; Sources / Q4, Q9
EVIDENCE: The revision addressing R-2 F-04 defines process accounting, sampling and timing statistics, but only requires recording hardware and OS build with each result. It does not require baseline and refactored macOS measurements on the same host or fix the Windows/Linux comparison hosts before measurement. A slower implementation measured on faster hardware could pass the ratios, while the same implementation on another permitted host could fail. Recording the difference afterwards does not make those verdicts comparable.
PROPOSAL: Retain the accepted ratios and establish comparison conditions before collecting the baseline, including the same macOS host and fixed native comparison hosts, power settings and workload conditions. Record those conditions with the results and require a new baseline when they change.

### R-4

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary, helper recovery; Design / Integration and feasibility, Windows process containment and command-delivery rules; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27
EVIDENCE: Design specifies a Windows job that terminates its processes when the shell's handle closes, then says the job has already ended the old helper's processes when that helper exits. These are different events: the shell survives helper failure and still holds its handle. Microsoft's [Job Objects documentation](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects) establishes that kill-on-close acts when the last job handle closes; helper termination alone does not trigger it. An active plugin or SSH descendant can therefore survive the stated recovery sequence. The AC-27 helper-kill scenario occurs mid-StartSession and does not require an existing descendant.
PROPOSAL: Specify explicit termination and verified cleanup of the old Windows job before starting its replacement. Add a native scenario that kills the helper during an established transport while the shell remains running, and verifies descendant termination before replacement begins.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper recovery; Design / Integration and feasibility, handshake and command-delivery rules; Acceptance Criteria / AC-27; Test Plan / AC-27; Sources / Q14
EVIDENCE: The revised rules addressing R-3 F-04 apply the 10-second handshake deadline and heartbeat failure handling only to a replacement. They leave an initial helper that never handshakes or stops responding without a defined transition. A helper that continues heartbeats while an admitted command stalls also escapes those checks. The claimed existing AWS stage-timeout protection does not establish that bound: ConnectionStateMachine.swift:419-427 awaits StartSession before entering the timeout at line 430, and withReauth at lines 680-710 adds no operation deadline. The restart budget is also unclear after a replacement survives 60 seconds: the general exit rule starts a replacement, while Q14 says one automatic restart, then an error.
PROPOSAL: Raise the remaining recovery choices as an Open Question covering initial startup, stalled commands and when the restart allowance resets. Define observable deadlines and terminal outcomes, and test these cases while preserving the no-replay rule.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Design / One implementation, several shells, lease ownership; Design / Integration and feasibility, separate SSH proxy and helper replacement; Design / Behavior, identity and local state, editor recovery and stable identities; Acceptance Criteria / AC-17, AC-18, AC-27; Test Plan / AC-17, AC-18, AC-27
EVIDENCE: The SSH proxy is explicitly outside the shell-helper pipe connection. RemoteSSHBridge.swift:115 makes it a ProxyCommand launched through the editor's SSH connection; lines 127-185 show that it independently authorizes and starts its plugin. Its lifetime depends on the lease's owner identity and generation at lines 40-63 and 188-203. Current leases use the app identity, supplied by RemoteDevelopmentStateMachine.swift:62-65 and written at lines 318-321. The new design does not decide whether Windows/Linux leases belong to the surviving shell or the replaceable helper. Helper containment therefore does not establish what happens to these external channels or their reusable leases when only the helper dies.
PROPOSAL: Decide lease ownership, invalidation and recovery across helper replacement, including treatment of existing editor channels and stale lease files. Add native helper-failure scenarios during active editor use that verify the chosen access policy and preserve unsaved windows.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Scope / compatibility and independently releasable artifacts; Design / Integration and feasibility, single-instance behavior and build handshake; Design / Migration, performance and release boundaries; Acceptance Criteria / AC-21, AC-24, AC-26, AC-27; Test Plan / AC-21, AC-24, AC-26, AC-27
EVIDENCE: Design requires a second launch to focus the running shell and requires matching shell/helper builds, but does not define installation, upgrade, rollback or uninstall while that shell and its helper remain active. The package checks do not require an active prior instance, and the mismatched-helper check does not cover replacing package files beneath a running pair. Deferring installation, preserving the old pair until exit and stopping it before replacement produce different connection and editor behavior. R-2 F-03 already requested the active upgrade case; private helpers and handshake rejection do not settle it.
PROPOSAL: Raise the live installation policy as an Open Question, including user consent for interruption and behavior after partial installation failure. Add native upgrade and rollback scenarios with an active prior shell/helper pair and verify the selected version, process ownership and connection outcome.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Design / Behavior, identity and local state, capability preflight; Acceptance Criteria / AC-25; Test Plan / AC-25
EVIDENCE: The native AC-25 proof treats an empty recording endpoint under AWS_ENDPOINT_URL as evidence of zero AWS calls. That override does not cover every existing AWS request path. STSPresigner.swift:16 and 71 constructs a regional sts.amazonaws.com URL directly, and STSIdentityResolver.swift:15-25 and 42-46 sends it through URLSession without consulting the override. A native action that performs this request before refusing a missing capability can leave the recording endpoint empty. The fake-port check does not establish that the native composition uses only the observed transports.
PROPOSAL: Observe outbound request attempts across all native HTTP paths and owned processes, or explicitly route every such path through the recording transport. Include a positive control demonstrating that a direct STS request before refusal makes the native proof fail.

### R-5

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design / Migration, performance and release boundaries, lines 455-462; Acceptance Criteria / AC-21; Test Plan / AC-21
EVIDENCE: The revision addressing R-4 F-04 promises that a failed rpm or deb transaction leaves the previous version installed. The selected apt installation path does not supply that guarantee: [Debian Policy, section 6.7](https://www.debian.org/doc/debian-policy/ch-maintainerscripts.html#details-of-configuration) specifies that configuration failures leave the new package Half-Configured without unwinding. No additional recovery mechanism is defined. Forcing only one unspecified failure per format can pass through a pre-unpack failure while missing this case.
PROPOSAL: Define recovery for failures before and after package replacement, with an owner question if automatic rollback is being replaced by explicit repair. Test a failure after unpacking and verify the selected package, application and persisted-state outcomes.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, live installation policy; Design / Migration, performance and release boundaries, lines 455-461; Acceptance Criteria / AC-21; Test Plan / AC-21; Sources / Q18
EVIDENCE: Design applies its non-interruption guarantee to installing, upgrading and removing a running client. AC-21 likewise includes a running prior version. Its proof tests active upgrades but performs uninstall only in the earlier ordinary package sequence. An uninstaller that terminates an active client without consent could pass every specified scenario. The changes addressing R-4 F-04 therefore leave active removal unverified.
PROPOSAL: Add native uninstall scenarios with an active connection, including refusal of interruption and the selected Linux behavior while files are removed or retained. Verify process ownership, connection continuity and cleanup after the user finally quits.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper lifetime; Design / Integration and feasibility, lines 245-256 and 282-292; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27; Sources / Q13, Q16
EVIDENCE: Linux cleanup depends on the helper reading stdin closure and exiting, or on the surviving shell stopping its unit. Neither path works when the helper is unresponsive and the shell then crashes. A transient service has the service manager as its parent, and its default lifetime follows its main process, as documented by [systemd-run](https://www.freedesktop.org/software/systemd/man/latest/systemd-run.html#Description) and [systemd.service](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html#ExitType=). Closing the shell's pipe does not itself stop that unit. The helper and active descendants can therefore survive without either specified cleanup actor.
PROPOSAL: Define supervision that ends the Linux unit even when the helper cannot process EOF and the shell is gone. Add a native scenario that suspends the helper, kills the shell, starts no replacement and verifies bounded cleanup of owned processes.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Design / Integration and feasibility, cancellation rules at lines 270-299; Design / Behavior, identity and local state, independent actions; Test Plan / AC-27; Sources / Q16
EVIDENCE: The command rules say cancelling one workflow never affects another. The new cancellation deadline addressing R-4 F-02 instead terminates the entire helper after an unconfirmed cancel, ending its other transports and editor leases. The escalation behavior is already specified, but the unconditional isolation wording overstates it.
PROPOSAL: Qualify workflow isolation as applying to cooperative cancellation and state that timeout escalation ends every workflow owned by that helper.

### R-6

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design / Migration, performance and release boundaries, lines 471-475; Acceptance Criteria / AC-21; Test Plan / AC-21, line 511
EVIDENCE: The revision addressing R-5 F-01 assumes that non-fatal maintainer scripts restrict failures to unpacking, which package managers undo. RPM has a separate file-commit phase after unpacking: [lib/fsm.cc:1061-1101](https://github.com/rpm-software-management/rpm/blob/rpm-6.0.0-release/lib/fsm.cc#L1061-L1101) replaces destinations sequentially and handles failure without restoring the previous payload. A later rename failure can therefore leave previously replaced application files missing. The specified unpacking failure test does not establish the promised previous-version recovery.
PROPOSAL: Define recovery after partial file replacement and test failure after at least one destination has been replaced. Raise an owner Open Question if satisfying that guarantee requires an additional recovery mechanism or replacing it with explicit repair.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary, lines 52-53; Design / Migration, performance and release boundaries, lines 460-469; Acceptance Criteria / AC-21; Test Plan / AC-21; Sources / Q18
EVIDENCE: The summary says Linux installation and removal wait for the user to quit. Design and AC-21's proof instead allow package changes while the client remains running, with specific errors if its helper subsequently needs replacement. The detailed behavior is defined; the summary describes a different timing policy.
PROPOSAL: Say that Linux leaves the running client active during upgrade or removal until the user quits, and mention the restart or quit requirement if its helper is lost.

### R-7

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, helper failure; Scope / native integration adapters; Design / One implementation, several shells, platform adapters; Design / Integration and feasibility, containment and editor recovery; Acceptance Criteria / AC-17, AC-18, AC-27; Test Plan / AC-17, AC-18, AC-27
EVIDENCE: Design terminates every process in the helper's container after helper failure while promising that VS Code retains unsaved windows. The current editor launcher invokes the editor through Process at SSMConnectKit/Sources/SSMConnectKit/StateMachine/RemoteDevelopmentStateMachine.swift:70-71 and 637-643. Reusing that launch inside the helper can place a newly started editor inside its teardown container. Windows child processes inherit job membership by default, according to Microsoft's [Job Objects documentation](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects); Linux unit cleanup kills its contained processes, as documented by [systemd.kill](https://www.freedesktop.org/software/systemd/man/latest/systemd.kill.html). The specification does not define how editor UI escapes that lifetime. AC-17's helper-failure scenario does not require VS Code to be initially closed, so it can pass using an existing editor process while missing this failure.
PROPOSAL: Specify that editor UI survives outside the helper's teardown container while its owned access channels remain revocable. Require native tests that start with VS Code closed, launch it through SSM Connect, create unsaved content and kill the helper, then verify that the editor survives and reconnects through recovery.

### R-8

NO FINDINGS

### R-9

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary, lines 67-74; Scope / AWS exclusions; Design / AWS client and First increment; Acceptance Criteria / AC-28; Test Plan / AC-23, AC-28; Tasks / T3-T5, T9
EVIDENCE: The revision replaces the SDK with an application-owned client, requires Windows/Linux to use it first, and removes the SDK from shipped artifacts. The active task sequence still requires finding a Windows-compatible SDK release in T3, records the owner decision as pending, requests SDK versions in T5, and moves SDK clients in T9. No task implements or verifies AC-28. Under the pinned feature-document rules, this populated task list makes a planned feature proceed to implementation without requiring replanning. Following it therefore returns to the dependency blocker this revision resolves.
PROPOSAL: Replan the unchecked task sequence around the selected AWS client, with failing parity tests first, native feasibility before extraction, and macOS cutover and dependency removal last. Preserve T3's investigation as historical evidence while removing its superseded requirement from the executable plan.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / One implementation, several shells, AWS boundary; Design / AWS client, lines 355-359; Acceptance Criteria / AC-28; Test Plan / AC-28
EVIDENCE: The new AC-28 proof compares retry counts for recorded responses but never checks retry delays or transport failures. The pinned SDK supplies [backoff configuration](https://github.com/smithy-lang/smithy-swift/blob/31336dfea2e448523630ea1fe4d83ddc1156de3c/Sources/SmithyRetriesAPI/RetryStrategyOptions.swift), and its [retry classifier](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/Retry/AWSRetryErrorInfoProvider.swift) handles closed connections and HTTP timeout and transient failures. A replacement that retries immediately and never retries a closed connection could pass the stated response-count comparisons and native success scenarios while violating the promised retry parity. This gap comes from the AWS-client replacement introduced in this revision.
PROPOSAL: Extend AC-28's proof with controlled-clock backoff checks and transport-failure scenarios against the pinned SDK behavior. Include cancellation during backoff and verify that it prevents another attempt.

### R-10

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, lines 355-358; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T34, T35
EVIDENCE: AC-28 and T34 use a local recording endpoint to establish endpoint parity. The pinned SDK's [EC2 endpoint resolver](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Services/AWSEC2/Sources/AWSEC2/Endpoints.swift) returns the supplied custom endpoint before evaluating its regional and partition rules. Comparing requests sent to that recorder therefore does not establish the promised production endpoint selection. A client with incorrect regional resolution could pass those comparisons and the native success check in one region. The new T34 carries this gap into the task sequence added for R-9 F-01.
PROPOSAL: Capture the SDK's resolved production endpoint before transport redirection, or compare resolver outputs separately without an endpoint override. Cover the regional and partition cases the replacement must preserve.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, lines 355-358; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T34, T35
EVIDENCE: The retry checks added for R-9 F-02 cover delays, transport failures and cancellation, but do not check configuration resolution. The application leaves retry options unset in Services/EC2Clients.swift:33-36 and Services/SSMClients.swift:29-32. The pinned SDK's [AWSRetryConfig.swift](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/Retry/AWSRetryConfig.swift) resolves AWS_MAX_ATTEMPTS, AWS_RETRY_MODE and shared-config values, including invalid-mode errors. A replacement that always uses three attempts and the default mode could pass every specified parity scenario while changing the current application's behavior for configured users.
PROPOSAL: Add parity cases for retry settings from the environment and shared AWS config, including precedence and invalid settings. Any intended removal of that existing behavior needs an owner decision.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T5, T27, T28, T29, T31, T36
EVIDENCE: AC-28 requires each of the 11 operations to succeed against AWS natively on every platform. The revised tasks addressing R-9 F-01 do not schedule that complete check. T5 records one AWS response on Windows and Fedora. T27-T29 list the native acceptance rows to execute but omit AC-28. T36 requires documented macOS flows, while T31 names AC-28 evidence after dependency inspection and release rebuilds. Those checks do not establish all 11 native operation successes, particularly on Windows and Ubuntu.
PROPOSAL: Add AC-28's operation checks to the native acceptance tasks for every matrix target. Require the final AC-28 evidence to include those executed results alongside the parity tests and artifact inspections.

### R-11

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, lines 355-359; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T34, T35
EVIDENCE: The configuration checks added for R-10 F-02 cover AWS_MAX_ATTEMPTS, AWS_RETRY_MODE and shared configuration, but omit AWS_NEW_RETRIES_2026. The pinned SDK reads that flag in [AWSRetryFeatures.swift](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/Retry/AWSRetryFeatures.swift). Its [configuration provider](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/AWSClientConfigDefaultsProvider.swift#L148-L159) passes the flag into retry strategy options. The pinned Smithy implementation changes backoff and retry quotas when it is enabled. A replacement that ignores this setting could pass the listed configuration cases while violating AC-28's retry-parity requirement.
PROPOSAL: Extend T34 and AC-28's proof to cover the flag enabled, disabled and unset, including its effects on backoff, retry-after handling and quotas. Preserve the SDK's behavior unless the owner explicitly decides otherwise.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, AWS client description; Design / AWS client, lines 341-364; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T34, T35, T27-T29, T31
EVIDENCE: The eleven-operation inventory covers SDK calls, but it does not cover every AWS request the application makes. Auth/STSIdentityResolver.swift:16-25 and 42-46 sends GetCallerIdentity directly through URLSession. ConnectionStateMachine.swift:529, WebForwardsStateMachine.swift:50 and RemoteDevelopmentStateMachine.swift:293 and 603 use that path. Design shares the STS signer but does not specify ownership of this HTTP request under the promise that every client reaches AWS through one client. The new AWS-client design and its eleven-operation proofs could therefore leave this existing request outside the required boundary.
PROPOSAL: Define whether the direct STS request moves into the common client or remains an explicit exception with its existing semantics. Add a check establishing the selected boundary for editor, web and multi-user desktop identity requests.

### R-12

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: AGENTS.md:27-28; Context / Owner summary; Scope / retained macOS behavior; Design / AWS client; Acceptance Criteria / AC-20, AC-28; Test Plan / AC-20, AC-28; Tasks / T34, T35, T36; Sources / Q21
EVIDENCE: AGENTS.md requires preserving existing macOS behavior. The fixed-policy revision addressing R-11 F-01 deliberately removes behavior controlled by retry environment variables and shared configuration. Services/EC2Clients.swift:33-36 leaves retry configuration unset, and the pinned SDK's [AWSRetryConfig.swift](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/Retry/AWSRetryConfig.swift) resolves those settings. Q21 records the owner's policy choice, but the repository instruction and unconditional preservation requirements retain the conflicting contract.
PROPOSAL: Raise an Open Question to authorize an explicit exception to the macOS preservation instruction for the selected retry-policy change. Fold the answer into the repository instruction and the affected preservation requirements without reopening the settled policy choice.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, endpoint preservation; Acceptance Criteria / AC-20, AC-28; Test Plan / AC-28; Tasks / T34, T35, T36
EVIDENCE: The current SDK also selects endpoints from configuration. Services/InstanceConnectProviding.swift:15-17 supplies no endpoint override or ignore flag; the pinned SDK client invokes configuredEndpoint before resolving its endpoint. Its [AWSEndpointConfig.swift](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/Endpoints/AWSEndpointConfig.swift) resolves service-specific and global environment endpoints, shared-config endpoints and the ignore setting. The regional comparisons explicitly run without an override, while recorder comparisons supply their own endpoint. A replacement that ignores configured endpoints can pass both checks while changing the current application's request destination.
PROPOSAL: Define and test configured-endpoint behavior, including precedence and the ignore setting, alongside regional resolution. Removing this existing behavior instead requires an owner decision and an explicit compatibility exception.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, STS retry policy; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T34, T35
EVIDENCE: The revision addressing R-11 F-02 adds the STS identity request to the shared client and requires it to follow the client's retry policy. The proof assigns response and retry comparisons to the 11 SDK operations; its explicit STS checks establish request bytes and one successful native call. Existing Auth/STSIdentityResolverTests.swift:16-28 replaces fetch with closures, so it cannot establish HTTP retry behavior. T34 calls the checks parity tests without distinguishing this newly required STS policy from today's direct path, which performs one fetch at Auth/STSIdentityResolver.swift:16-22 and 45.
PROPOSAL: Add explicit STS failure scenarios establishing the selected shared policy, including retryable responses, terminal rejection, backoff and cancellation. State that these expectations come from the new policy rather than retry parity with the old direct request.

### R-13

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: AGENTS.md:27-31; Context / Owner summary; Scope / macOS preservation; Design / Behavior, identity and local state; Design / AWS client; Acceptance Criteria / AC-20, AC-28; Test Plan / AC-20, AC-28; Tasks / T35, T36; Sources / Q21, Q22, Q23
EVIDENCE: STSIdentityResolver.swift:16-22 and 45 makes one HTTP request and rejects a non-success response. Design:371-375 explicitly introduces retries for that request, but then names ignoring retry settings and configured endpoints as the only intended differences. AGENTS.md and AC-20 name only those two exceptions. A 503 followed by 200 fails under the existing implementation and succeeds under AC-28's new STS policy, even with no settings configured. The STS failure checks added in response to R-12 F-03 make this additional behavior change explicit without reconciling the preservation contract.
PROPOSAL: Raise an Open Question authorizing the STS retry behavior as an additional compatibility exception, or deciding how to preserve the existing behavior. Apply the answer consistently to the repository instructions, summary, preservation requirements and proofs.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, helper failure; Design / Integration and feasibility, process containment and editor leases; Acceptance Criteria / AC-17, AC-18, AC-27; Test Plan / AC-17, AC-18, AC-27; Tasks / T16, T18, T19, T23, T24
EVIDENCE: Design:283-295 places VS Code outside the helper's container and preserves its separate SSH proxy. RemoteSSHBridge.swift:115 and 174-185 shows that the editor's ProxyCommand starts its own Session Manager plugin. Those processes therefore do not inherit the helper's job or systemd unit. Their cleanup instead depends on the proxy executing its polling loop at lines 188-203. Suspending that proxy before killing the shell leaves its plugin outside the container being terminated, with no specified independent cleanup actor. T16 changes lease ownership but does not settle this failure path, and the native containment checks primarily inspect helper descendants.
PROPOSAL: Define containment or independent supervision for editor proxy channels when the proxy cannot execute lease cleanup. Add a native scenario that suspends the proxy, terminates the shell or helper, and verifies bounded channel cleanup while VS Code and its unsaved content survive.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Scope / independently releasable artifacts and distribution; Design / Migration, performance and release boundaries; Acceptance Criteria / AC-24; Test Plan / AC-24; Tasks / T21, T26, T31
EVIDENCE: Design retains release.yml while adding Windows and Linux publication workflows. The existing workflow computes and creates the version tag at .github/workflows/release.yml:34-39, then creates the GitHub Release only after the macOS build succeeds at lines 68-88. AC-24's proof requires publishing one platform without publishing another. The document does not define how Windows or Linux obtains a release when macOS fails or does not run, who owns release creation across concurrent workflows, or what happens when macOS later encounters an existing release. The pinned delivery convention requires one version authority and one release publication owner.
PROPOSAL: Raise an Open Question selecting the release coordination policy, then name its version authority, release owner and retry behavior. Extend AC-24's proof to cover Windows or Linux publication without a macOS artifact, concurrent completion and retry after partial publication.

### R-14

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: AGENTS.md / macOS preservation exceptions; Context / Owner summary, AWS client; Scope / macOS behavior preservation; Design / AWS client; Acceptance Criteria / AC-20, AC-28; Test Plan / AC-28; Tasks / T34, T35, T36; Sources / Q22-Q24
EVIDENCE: STSPresigner.swift:16 hardcodes sts.<region>.amazonaws.com, and STSIdentityResolver.swift:43-45 sends that URL. For cn-north-1, the pinned SDK's [STS resolver](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Services/AWSSTS/Sources/AWSSTS/Endpoints.swift) instead uses the [China partition suffix](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSSDKDynamic/Sources/AWSSDKDynamic/Partitions.swift), amazonaws.com.cn. AC-28's proof requires resolver parity for every service in China and byte-for-byte preservation of today's direct STS request. Both cannot hold there. The previous revision restores explicit STS request preservation while retaining the broader partition requirement.
PROPOSAL: Raise an Open Question deciding the STS endpoint policy for China. Reconcile the preservation contract, endpoint requirements and fixtures with that decision.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Scope / independently releasable artifacts and distribution; Design / Migration, performance and release boundaries, lines 527-539; Acceptance Criteria / AC-20, AC-24; Test Plan / AC-24; Tasks / T21, T26, T31; Sources / Q26
EVIDENCE: The release policy added for R-13 F-03 permits replacing an asset when its platform job is rerun. The retained [Homebrew sync at c2baa6738ba7e902fe0c3275ec24dbd06fa58497](https://github.com/vhco-pro/homebrew-tap/blob/c2baa6738ba7e902fe0c3275ec24dbd06fa58497/.github/workflows/sync-cask.yml#L26) exits when the release version already matches the cask. Replacing that version's ZIP with different bytes therefore leaves its recorded checksum stale. AC-24 checks replacement isolation and the WinGet checksum, but never verifies Homebrew installation after replacement.
PROPOSAL: Raise an Open Question choosing immutable published assets on retry or coordinated replacement of downstream checksums. Add a release retry scenario that verifies installation through the retained distribution paths after their manifests have already consumed the original assets.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, Linux installation behavior; Design / Migration, performance and release boundaries, lines 543-558; Acceptance Criteria / AC-21; Test Plan / AC-21; Tasks / T22, T26, T29; Sources / Q18
EVIDENCE: Linux installation and removal promise that the running client keeps working until quit, but define recovery only when its helper dies. A surviving helper still launches executables later: BundledPluginTunnel.swift:56-65 checks the plugin pathname before launch, and RemoteSSHBridge.swift:115 and 174-184 uses separate proxy/plugin paths. An isolated Linux executable-unlink probe observed that the running helper survived removal while a subsequent child launch failed with status 127. The document does not define retention of these files or the outcome of later actions; AC-21 exercises existing connection continuity and helper death only.
PROPOSAL: Define how later plugin and editor-channel launches work after Linux upgrade or removal, raising an Open Question for any narrower continuation guarantee. Extend AC-21 to request those actions while the original helper remains alive after each package operation.

### R-15

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: AGENTS.md:28-32; Context / Owner summary:73-76; Design / AWS client:376-385; Acceptance Criteria / AC-20, AC-28; Test Plan / AC-28; Tasks / T34, T35; Sources / Q27
EVIDENCE: The revision addressing R-14 F-01 adds the China endpoint exception to the repository instruction, Design, AC-20 and AC-28's proof, but AC-28 still requires the STS identity request to send “the same request as today's direct path” without that exception. STSPresigner.swift:16 and 71 constructs the original request with an amazonaws.com host. Design:379-382 and Test Plan:612 require an amazonaws.com.cn host in China. Both requests cannot satisfy AC-28's unconditional equality requirement.
PROPOSAL: Qualify AC-28's STS request-preservation clause with the already selected China endpoint exception. Apply that qualification consistently to the fixture and parity-test task descriptions.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Integration and feasibility:294-296, 331-340; Design / Migration, performance and release boundaries:551-559; Acceptance Criteria / AC-17, AC-21; Test Plan / AC-17, AC-21; Tasks / T16, T22, T29; Sources / Q29
EVIDENCE: The revision addressing R-14 F-03 requires the shell and helper to check the installed build before launching executables and refuse every new action after Linux upgrade or removal. The editor proxy has an independent entry point: RemoteSSHBridge.swift:115 installs it as VS Code's SSH ProxyCommand, and lines 134-146 authorize a new channel through AWS before lines 174-184 launch its plugin. Neither launch requires a command through the shell or helper. The document does not define how this path enforces the new restriction, including when an upgraded proxy reads a surviving old helper's lease or removal deletes the configured proxy pathname. AC-21 exercises new connections and VS Code actions through the running client, without explicitly exercising a new channel requested by an existing VS Code window.
PROPOSAL: Define how VS Code-originated channel requests behave after upgrade and removal, including validation against the lease owner's build and treatment of missing executables. Add native scenarios using an existing VS Code window while the original helper remains alive.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:52-54; Design / Migration, performance and release boundaries:554-559; Test Plan / AC-21; Tasks / T22, T29; Sources / Q29
EVIDENCE: The owner summary says the running Linux app “keeps working until the user quits” and asks for restart or quit if its helper dies. The revision addressing R-14 F-03 instead preserves established connections while refusing every new action immediately after upgrade or removal, even when the helper remains healthy. Design:554-559, Test Plan:605 and Sources:1045-1046 state that narrower continuation guarantee. The summary omits the newly selected restriction and still describes helper loss as the trigger.
PROPOSAL: Refresh the owner summary to distinguish continued established connections from refused new actions after Linux upgrade or removal, including when the helper remains healthy.

### R-16

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:52-56; Design / Migration, performance and release boundaries:552-573; Acceptance Criteria / AC-21; Test Plan / AC-21; Tasks / T16, T22, T26, T29; Sources / Q29, Q30
EVIDENCE: The summary requires refusal from the moment the Linux package changes. Design specifies checking the installed build before launches, but does not define how that check establishes a consistent payload during replacement or after a failed replacement. RPM replaces destinations sequentially at [fsm.cc:1061-1087](https://github.com/rpm-software-management/rpm/blob/rpm-6.0.0-release/lib/fsm.cc#L1061), so an old build marker can coexist with replaced executables. AC-21 checks actions after upgrade or removal, and repairs a failed install before checking the client. It does not exercise a running client's actions during replacement or before repair. The restriction introduced for R-14 F-03 and extended for R-15 F-02 therefore leaves this concurrent path undefined.
PROPOSAL: Define how action admission establishes package consistency during replacement and after an interrupted install, within the maintainer-script restriction. Add native scenarios that pause replacement after one file changes and attempt actions through both the running client and an existing VS Code window.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Scope / preservation of profile compatibility and consent; Design / Behavior, identity and local state; Design / Migration, performance and release boundaries, uninstall behavior; Acceptance Criteria / AC-16, AC-21; Test Plan / AC-21; Tasks / T26, T29
EVIDENCE: AC-21's Linux uninstall proof requires that after quitting, “no owned process or file remains.” It does not distinguish package files and temporary access artifacts from retained profiles, browser data, routing files and restore journals. The preserved browser contract explicitly retains PAC/configuration artifacts after app exit and excludes silent deletion of managed browser data at docs/specs/browser-bootstrap.spec.md:231-247. A literal implementation of the uninstall proof would remove these artifacts; an implementation retaining them would fail that reading of the proof.
PROPOSAL: Define the uninstall residue scope and which user data and routing artifacts remain. Raise the deletion policy as an Open Question, then make AC-21's proof distinguish removable package and transport residue from intentionally retained state.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Scope / independently releasable artifacts; Design / Migration, performance and release boundaries:534-550; Acceptance Criteria / AC-24; Test Plan / AC-24; Tasks / T21, T26, T31; Sources / Q26, Q28
EVIDENCE: The release policy introduced for R-13 F-03 allows a published release without a macOS ZIP while retaining Homebrew distribution. The retained [sync-cask.yml](https://github.com/vhco-pro/homebrew-tap/blob/c2baa6738ba7e902fe0c3275ec24dbd06fa58497/.github/workflows/sync-cask.yml) selects only the latest release with `gh release view` and downloads that release's ZIP. A Windows/Linux-only latest release makes this sync fail. If an older release's macOS job later succeeds while the latest release still lacks its ZIP, that older macOS artifact is never selected. The document does not define this downstream outcome, and AC-24 does not test releases completing out of version order.
PROPOSAL: Define how Homebrew selects and discovers available macOS artifacts under partial publication, including late completion of an older release. Name any affected downstream workflow and add an out-of-order publication scenario to AC-24.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:47-51; Design / Integration and feasibility, helper restart rules; Test Plan / AC-27; Tasks / T18, T23; Sources / Q14, Q16
EVIDENCE: The owner summary says that if the helper stops, “one replacement starts before the app shows an error with Retry.” Design limits automatic replacements and explicitly includes first-helper failure among cases where no replacement starts. AC-27 also requires an initial handshake failure to show the error without an automatic restart. The summary promises recovery in cases where the detailed policy deliberately refuses it.
PROPOSAL: State the bounded restart policy in the summary, including initial startup failure and an exhausted replacement allowance. Keep the already selected detailed policy unchanged.

### R-17

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:53-56; Design / Migration, performance and release boundaries:556-574; Acceptance Criteria / AC-21; Test Plan / AC-21; Tasks / T16, T22, T26, T29; Sources / Q29-Q31
EVIDENCE: The per-executable checks addressing R-16 F-01 do not establish refusal from the moment any package file changes. Consider an upgrade paused after replacing only the helper executable. The old helper remains running, while the installed proxy and plugin still belong to its old build. A new channel from an existing VS Code window passes every specified proxy check: its build matches the lease owner and its plugin hash matches. No specified check examines the replaced helper pathname. RemoteSSHBridge.swift:134-146 independently authorizes that channel through AWS. The new AC-21 partial-upgrade scenario therefore requires a refusal that the defined checks do not establish.
PROPOSAL: Define how action admission detects package replacement across both client and independent proxy paths, including changes concurrent with admission, or raise an Open Question narrowing the immediate-refusal guarantee. Test replacement of the helper alone while the proxy and plugin remain unchanged.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Migration, performance and release boundaries:535-546; Acceptance Criteria / AC-24; Test Plan / AC-24; Tasks / T21, T31; Sources / Q33
EVIDENCE: The latest-release policy addressing R-16 F-03 leaves concurrent workflow runs undefined. An older macOS job can check that no newer release has a ZIP, pause, then resume after a newer job uploads its ZIP and marks its release latest. The older job can then overwrite that mark using its earlier decision. The specified AC-24 scenario starts the older upload after the newer ZIP already exists, so it does not exercise this interleaving. The retained Homebrew sync reads the latest release, making this a distribution regression. The pinned conventions/delivery.md also requires serialization where competing publication runs could conflict.
PROPOSAL: Define serialization covering the latest-release eligibility check and update across workflow runs. Add a scenario that pauses the older job after its eligibility check, completes the newer publication, then resumes the older job and verifies that Homebrew still selects the newer ZIP.

### R-18

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design / Integration and feasibility:268-283, 307-339; Design / Migration, performance and release boundaries:565-574; Test Plan / AC-21; Tasks / T29; Sources / Q34
EVIDENCE: The partial-upgrade scenario added for R-17 F-01 says that starting a new connection “needs a new helper” and must refuse after only the helper executable is replaced. Design instead keeps one helper per shell, accepting commands until it stops. With that old helper still healthy and the plugin unchanged, another connection needs no helper launch and uses only its original build. The narrowed Design explicitly permits such actions during partial upgrade, but AC-21's proof rejects them.
PROPOSAL: Align the partial-upgrade scenario with the persistent helper and the selected unchanged-file policy. Test refusal of an actual helper replacement separately from a connection command handled by the surviving helper.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:53-57; Design / Migration, performance and release boundaries:565-578; Acceptance Criteria / AC-21; Test Plan / AC-21; Tasks / T16, T22, T26, T29; Sources / Q31, Q34
EVIDENCE: The revision addressing R-17 F-01 narrows the guarantee to never launching a mixed build, but specifies only checking an executable before launching it. Replacement between those operations remains undefined. An isolated Linux probe hashed a temporary copy of /usr/bin/true, replaced its pathname with /usr/bin/false, then launched that pathname. It observed checked_original_file=True, pathname_changed_after_check=True and launched_exit_status=1. Current launch paths likewise execute by pathname at BundledPluginTunnel.swift:87-93 and RemoteSSHBridge.swift:174-184. AC-21 pauses replacement before actions begin, so it does not exercise this interleaving.
PROPOSAL: Define how execution remains bound to the validated file during concurrent package replacement, raising the mechanism or guarantee change as an Open Question. Add scenarios that replace the helper or plugin after validation but before execution, including the independent editor proxy path.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: AGENTS.md:27-32; Context / Owner summary:75-79; Scope / macOS behavior preservation; Design / AWS client:386-388; Design / Behavior, identity and local state:444-451; Acceptance Criteria / AC-20, AC-25; Test Plan / AC-20, AC-25; Tasks / T12, T13, T27; Sources / Q11
EVIDENCE: Repository instructions require preserving existing macOS behavior with three named AWS-client exceptions. Design and AC-25 additionally require refusing a missing plugin before any AWS call on macOS. Today's ConnectionStateMachine.swift authenticates at lines 304-312, can start the instance at lines 347-358, and requests an SSM session at lines 419-426 before BundledPluginTunnel.swift:56-64 detects the missing plugin. The proposed preflight therefore changes remote side effects and failure behavior beyond the three declared exceptions. The preservation contract and preflight requirement cannot both describe that case.
PROPOSAL: Raise an Open Question deciding whether early capability refusal is an additional authorized macOS behavior change. Reconcile AGENTS.md, the preservation clauses, AC-20 and the preflight proofs with the owner's decision.

### R-19

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:53-57; Design / Migration, performance and release boundaries:569-585; Test Plan / AC-21; Tasks / T22, T29; Sources / Q29, Q31, Q34
EVIDENCE: Design requires every new action launching a file to refuse after a completed Linux upgrade, but specifies executable build checks and the bundled plugin's expected hash. An upgrade can retain the same upstream plugin bytes. The running old helper then passes the plugin hash check and can start another connection without launching the replaced helper or proxy. The existing plugin is independently pinned at scripts/fetch-plugin.sh:18-24; no requirement makes its bytes change with each application release. AC-21 nevertheless requires this connection to refuse without launching anything or calling AWS. The persistent-helper correction addressing R-18 F-01 resolves the partial-upgrade scenario but leaves this completed-upgrade case unresolved.
PROPOSAL: Define how completed upgrades are detected when the bundled plugin remains identical, or raise an Open Question narrowing the refusal policy. Add a native upgrade scenario whose two application builds contain the same plugin.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:53-57; Design / Migration, performance and release boundaries:569-583; Test Plan / AC-21, no-mixed-build assertion; Sources / Q34, Q36
EVIDENCE: The summary promises that the running Linux app never starts a file from a different build, and Design says a partial install never starts a mixed build. Lines 579-583 explicitly permit a plugin replaced between validation and execution to run the newer bundled plugin. That exception, introduced in response to R-18 F-02 and recorded as Q36, permits the behavior the blanket guarantees prohibit. The owner summary therefore overstates the selected protection.
PROPOSAL: State the already selected plugin race exception in the owner summary and qualify the unconditional no-mixed-build clauses. Make the corresponding AC-21 assertion explicitly distinguish replacement detected before launch from the accepted check-to-start race.

### R-20

NO FINDINGS

### R-21

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, lines 382-394; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T42, T43; Sources / clock-skew decision, lines 1228-1229
EVIDENCE: The new clock-skew revision defines storing and retaining corrections but omits their removal. The pinned [AWSClockSkewProvider](https://github.com/awslabs/aws-sdk-swift/blob/b60b2f0805a6177cf0bc181c973134281fbff972/Sources/Core/AWSClientRuntime/Sources/AWSClientRuntime/ClockSkew/AWSClockSkewProvider.swift#L24-L47) clears an existing correction when a subsequent skew error has a near, missing or invalid Date header. Its calculation also uses the unadjusted local timestamp: [SigV4Signer](https://github.com/smithy-lang/smithy-swift/blob/31336dfea2e448523630ea1fe4d83ddc1156de3c/Sources/SmithyHTTPAuth/SigV4Signer.swift#L55-L79) records Date() separately from the corrected signing date at line 142. Design's “time it signed at” does not distinguish those timestamps. The listed proofs can pass without establishing recovery when the local clock changes after a correction was learned.
PROPOSAL: Define calculation from the unadjusted local timestamp and the SDK's transitions for clearing an existing correction. Extend T42 and AC-28's proof with an already-corrected client whose local clock is subsequently repaired, plus missing and invalid Date headers.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, per-host correction and changed-offset retry, lines 382-391; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T42, T43
EVIDENCE: The revision introduces shared mutable clock state without defining concurrent updates. The pinned [ClockSkewStore](https://github.com/smithy-lang/smithy-swift/blob/31336dfea2e448523630ea1fe4d83ddc1156de3c/Sources/ClientRuntime/ClockSkew/ClockSkewStore.swift#L10-L41) serializes comparison, replacement and the returned changed flag in one actor operation. With two simultaneous AuthFailure responses for the same host and offset, only the first update changes that store. Separate reads and writes could let both callers report a change and retry. Every stated sequential skew check could pass while that behavior differs from the SDK.
PROPOSAL: Specify process-wide sharing and atomic comparison, update and changed-result semantics. Add concurrent same-host failure checks that compare resulting retries with the pinned SDK.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 71-93; Context / Observed credential-free portability results, lines 183-185; Design / First increment; Tasks / T32-T43, T4, T5; Sources / clock-skew decision
EVIDENCE: Frontmatter identifies clock-skew correction as the current revision, but the owner summary does not explain that change since the latest acceptance. It still describes authentication and transports as unverified and authorization as limited to credential-free spikes. T5 now records native SSO authorization, refresh and usable SSM traffic on Windows and Fedora, while T33 and T35 record completed client checks. These records are not independently established native proof in this review, but their presence conflicts with the summary's unqualified account of progress. The pinned feature-document standard requires refreshing the summary when proof or decisions change.
PROPOSAL: Refresh the summary to explain the clock-skew addition and distinguish recorded subset results from remaining full-workflow acceptance. Reconcile the authorization wording with the authority actually granted for completed tasks, preserving separate permission boundaries for future operations.

### R-22

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:76-77; Design / AWS client:380-406; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T39, T35, T42, T43
EVIDENCE: The pinned SDK's [DefaultRetryStrategy](https://github.com/smithy-lang/smithy-swift/blob/31336dfea2e448523630ea1fe4d83ddc1156de3c/Sources/SmithyRetries/DefaultRetryStrategy/DefaultRetryStrategy.swift) checks a shared retry quota before retrying, including clock-skew retries. Its [RetryQuota](https://github.com/smithy-lang/smithy-swift/blob/31336dfea2e448523630ea1fe4d83ddc1156de3c/Sources/SmithyRetries/DefaultRetryStrategy/RetryQuota.swift) defines consumption, exhaustion and replenishment. The document promises SDK-default retry parity but specifies none of these transitions. The recorder explicitly creates fresh clients to prevent quota carryover at SSMConnectKit/Tools/FixtureRecorder/Sources/FixtureRecorder/Retries.swift:45-54. Today's authorization flow reuses one SDK client across device-token polling at AWSAuthProvider.swift:142-198, so quota depletion can affect actual behavior. A replacement without quotas can pass every listed isolated scenario while continuing retries the SDK would refuse.
PROPOSAL: Define quota scope and transitions to match the pinned SDK. Add repeated-call parity checks covering exhaustion, replenishment and clock-skew retries when quota is exhausted.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:89-94; Design / First increment:434-439; Test Plan / AC-23; Tasks / increment description:684-688, T4, T5
EVIDENCE: T5 is marked complete although its cited driver does not establish usable remote traffic or pending-action cancellation. HelperSpike/main.swift:175-187 reports tunnelReady after tcpConnects; lines 198-226 only connect to the local listener and close, without sending or receiving payload. drive.py:83-116 then refreshes, stops an established tunnel and quits. The helper has no cancel command at main.swift:51-69, and its input loop awaits each command at lines 237-242 before reading another. These checks can succeed without proving the remote forwarding path or cancellation of an in-flight action, both required before broad extraction.
PROPOSAL: Preserve the recorded subset results while identifying these missing checks. Add explicit tasks before extraction that verify a response through the remote service and cancel a pending action on both native feasibility targets.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:84-87; Design / AWS client:407-415; Tasks / T5
EVIDENCE: The summary added when addressing R-21 says the motivating clock failure occurs where today's app would recover. However, T5's driver requests identity before DescribeInstances or StartSession at drive.py:71-83. Today's STSIdentityResolver.swift:16-22,42-46 signs with local time, sends once and rejects a non-success response without learning clock skew. Design explicitly preserves that behavior at lines 411-415. SDK clock correction therefore does not establish recovery for the complete motivating sequence, and the revised client deliberately retains this limitation.
PROPOSAL: Limit the recovery claim to SDK-managed signed requests and explain that the direct STS identity path still fails under clock skew. Preserve the selected single-attempt STS policy.

### R-23

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter / covers:7-17; Context / Owner summary:90-97; Design / First increment:447-452; Test Plan / AC-23; Tasks / T4, T5, T44
EVIDENCE: The coverage list includes spikes/swift-portability/ but omits spikes/helper-feasibility/. T4 and the new T44 modify that omitted directory, and T5 relies on its driver for the mandatory native feasibility proof before extraction. The pinned feature-document standard requires covers to include every path affecting the feature. These proof-producing files therefore fall outside the declared coverage used by freshness and feature-tree checks. The T44 addition addressing R-22 F-02 leaves this omission in place.
PROPOSAL: Add spikes/helper-feasibility/ to covers so changes to the helper, driver and build scripts participate in feature verification.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Tasks / T43:725, T45:727
EVIDENCE: The quota work addressing R-22 F-01 puts implementation in T43, whose completion requires T45 to pass. T45 appears later and must first demonstrate tests failing because the client has no retry quota. Following the listed order cannot establish both done conditions: T43 requires unwritten tests, and completing its quota implementation removes T45's required failing state. The pinned standard requires dependency order with failing tests first.
PROPOSAL: Move T45 before T43, preserving both task IDs. Record its expected failure before implementing the quota.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Tasks / T4:728
EVIDENCE: T4 describes the helper as built from current SSO, SSM and plugin sources behind stub UI ports. spikes/helper-feasibility/run.sh:11-12 and run.ps1:10-11 copy only SSMSessionResponse, AWSRegion and IdentityMapper. HelperSpike/main.swift:78-127 implements its own authorization and refresh harness, and lines 148-195 implement its plugin orchestration. The task overstates source reuse, although its native-build done condition is unchanged.
PROPOSAL: Describe T4 as a feasibility harness using the AWS client and the three reused portable types. Retain the distinction between this subset evidence and final workflow integration.

### R-24

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design / AWS client, direct STS request; Acceptance Criteria / AC-28; Test Plan / AC-28; Tasks / T35, T36
EVIDENCE: T35 is checked and explicitly includes moving STSIdentityResolver onto the shared client. However, SSMConnectKit/Sources/SSMConnectKit/Auth/STSIdentityResolver.swift:16-25 still owns its URLSession transport, and lines 42-46 still send through that transport. STSPresigner.swift:16 also retains the hardcoded amazonaws.com host. Only its signer delegates to SSMConnectAWSClient. The standalone package checks cited under T35 cannot exercise this production resolver. T36 describes switching the SDK adapters but does not explicitly carry this unfinished direct-request migration.
PROPOSAL: Preserve the standalone client results while recording the production STS adapter migration as unfinished and assigning it an unchecked task. Require a production-resolver transport test establishing shared-client use, the China endpoint and the preserved single-attempt behavior.

### R-25

NO FINDINGS

### R-26

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:96-102; Scope / Windows and Linux interface parity:237-239; Design / Windows and Linux parity with the macOS interface:618-644; Acceptance Criteria / AC-29; Test Plan / AC-29
EVIDENCE: The new parity section says its view-reading check lists every control, but its enumerated control types omit Stepper. SettingsView.swift:59-64 uses a Stepper for clipboard auto-clear seconds, a setting Design explicitly includes at lines 618-619. The scanner and inventory-driven tests can therefore pass while that setting has no inventory entry or Windows/Linux control. AboutView.swift:73-90 also contains Link and DisclosureGroup controls outside the enumerated types.
PROPOSAL: Make discovery cover the control types present in the selected macOS surfaces, including Stepper. Demonstrate that removing the clipboard-setting entry causes the check to fail.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:96-102; Scope / Windows and Linux interface parity:237-239; Design / Windows and Linux parity with the macOS interface:588-644; Acceptance Criteria / AC-29; Test Plan / AC-29
EVIDENCE: AC-29 requires macOS availability rules, but its shell proofs check control existence, command frames and confirmations. They never require visibility or enabled-state assertions. MenuContentView.swift:94-103 offers Stop Workstation only while connected, and lines 117-122 disable recovery entry during opening while offering Cancel Recovery during recovery. Existing TrayMenu.cs:11-15 and linux/src/tray.cpp:11-15 create always-enabled actions. Extending those menus with every command and confirmation can satisfy the stated drive-through checks while retaining incorrect availability.
PROPOSAL: Add expected visibility and enabled states to the parity checks. Exercise representative disconnected, connecting, connected and recovering states, asserting that unavailable controls cannot dispatch commands.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:96-102; Design / Integration and feasibility:354-379; Design / Windows and Linux parity with the macOS interface:607-611,633-650; Acceptance Criteria / AC-27, AC-29; Test Plan / AC-27, AC-29
EVIDENCE: The new parity scope includes Cancel Recovery, Stop Remote Access and Restore Editor Setup, while requiring every new command to follow one-command-per-workflow admission. HelperSession.swift:108-110 rejects another command for a running workflow before executing its handler; cancellation instead uses a separate cancel frame at lines 78-79. On macOS, Cancel Recovery is available during recovery and cancels its active task directly (MenuContentView.swift:121-122; RemoteDevelopmentStateMachine.swift:159-168). The document does not specify how these interrupting controls reach that behavior while their workflow already has an admitted command. The command-table inventory requirement also does not explain how a cancellation frame qualifies.
PROPOSAL: Raise an owner question selecting the interruption policy for these controls, preferably using the existing cancellation path where appropriate. Specify their inventory representation and test interruption during an active workflow, terminal results and preservation of unrelated workflows.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:103-107; Design / DCV connection file lifetime:660-669; Acceptance Criteria / AC-30; Test Plan / AC-30
EVIDENCE: The new lifetime section says quit cleanup and the next-connect sweep already remove waiting or orphaned DCV files. ShellRequests.swift:60-77 implements delayed deletion and a sweep method, but registers no quit cleanup. HelperExit.end at HelperRuntime.swift:422-424 shuts down commands and runs registered handlers; ConnectionStateMachine.swift:131-140 registers only tunnel termination. The sole production call to dcv.sweepOrphanedFiles is ConnectionStateMachine.onLaunch at lines 170-172, and neither the helper entry point nor HelperRuntime invokes that method. The helper's connect path at HelperRuntime.swift:286-300 does not sweep. These are missing cleanup paths, not behavior preserved by changing the delay.
PROPOSAL: Describe quit cleanup and the next-connect sweep as implementation work required by this revision. Require tests through the production helper shutdown and connect entry points, establishing cleanup before the 120-second timer expires and after a simulated crash.

### R-27

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:100-104; Design / Windows and Linux parity with the macOS interface:610-613,650-669; Acceptance Criteria / AC-29; Test Plan / AC-29
EVIDENCE: The cancellation policy added after R-26 F-03 assumes a running helper command always exists. Replacement review outlives its command: RemoteDevelopmentStateMachine.swift:378-382 sets pendingReplacement and throws, while HelperRuntime.swift:325-334 finishes openEditor and HelperSession.swift:140-142 removes the command. Automatic editor recovery also starts independently through RemoteDevelopmentStateMachine.swift:412-439 after the opening command finishes. A cancel frame only cancels running[id] at HelperSession.swift:78-79, so it cannot clear these states. The new proof exercises cancel controls only with a command running and can pass while these controls do nothing during replacement review or automatic recovery.
PROPOSAL: Define how cancellation reaches the shared workflow when no admitted command remains, raising an owner question if that requires changing the selected policy. Add proofs for replacement review and automatic recovery after the initiating command has terminated, checking the resulting workflow state and preservation of unrelated workflows.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Design / DCV connection file lifetime:693-698
EVIDENCE: The cleanup explanation addressing R-26 F-04 says the helper's quit work runs only registered tunnel termination. RemoteDevelopmentStateMachine.swift:83 and WebForwardsStateMachine.swift:65 also register quit handlers, and HelperExit.end runs those handlers at HelperRuntime.swift:422-424. The narrower claim that DCV file cleanup is missing remains correct.
PROPOSAL: Say that existing quit handlers clean up desktop, editor and forwarding resources but do not remove waiting DCV connection files.

### R-28

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:97-103; Design / Integration and feasibility:356-381; Design / Windows and Linux parity with the macOS interface:657-680; Acceptance Criteria / AC-27, AC-29; Test Plan / AC-27, AC-29
EVIDENCE: The fallback added after R-27 F-01 distinguishes a running command from recovery that outlives it, but leaves their transition undefined. HelperSession.swift:140-142 removes the running command before sending its result, and lines 78-79 ignore cancellation for an absent command. A shell can therefore send cancel while it still considers Open VS Code running, after the helper has finished it with pendingReplacement still set (RemoteDevelopmentStateMachine.swift:378-382). The late cancel does nothing, and the arriving terminal result removes the shell's pending entry, so its cancellation timeout does not recover the situation (linux/src/helper_host.cpp:159-174; windows/src/SSMConnect.App/Helper/HelperHost.cs:166-177,300-305). The proof tests running-command and no-command cases separately and can pass while Cancel Replacement Recovery fails at this boundary.
PROPOSAL: Define how the requested workflow cancellation completes when the initiating command finishes before the cancel arrives, preserving generation checks and the prohibition on replaying the original action. Add a deterministic proof that delays terminal-result delivery, sends cancellation after helper completion, and verifies that pending recovery clears without affecting another workflow.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:104-110; Design / DCV connection file lifetime:694-715; Acceptance Criteria / AC-30; Test Plan / AC-30
EVIDENCE: The new next-connect sweep has no proof distinguishing crashed-helper leftovers from files still within a live helper's 120-second window. ShellRequests.swift:73-77 implements sweepOrphanedFiles by deleting every matching DCV file in its directory, without checking its owner or pending deletion. Connecting this existing method to each helper connect would pass the specified leftover-file proof, but a disconnect and reconnect within 120 seconds would delete the preceding connection file early. AC-30 permits early removal at Quit or following a crash, not an ordinary reconnect.
PROPOSAL: Specify that the sweep preserves files whose live launch window has not expired. Add a back-to-back connect proof that verifies the earlier file survives until its own deadline while genuine crashed-helper leftovers are removed.

### R-29

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:105-109; Design / DCV connection file lifetime:709-724; Acceptance Criteria / AC-30; Test Plan / AC-30
EVIDENCE: The modification-time rule added to address R-28 F-02 does not reliably preserve a live file's 120-second window. ShellRequests.swift:64-69 writes the file before starting its duration-based deletion task. If the system clock advances five minutes ten seconds later, a reconnect's modification-time sweep sees a 310-second-old file even though 110 seconds remain in its launch window. It can delete the file before a cold Viewer reads it. The proposed back-to-back connect proof keeps the clock unchanged and would pass this implementation.
PROPOSAL: Exclude files whose launch windows remain active in the current helper from the modification-time orphan sweep. Add a controlled-clock reconnect check showing that a forward clock correction cannot delete those files early.

### R-30

NO FINDINGS

### R-31

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / status_description; Context / Owner summary:122-125; Design / AWS client:428; Test Plan / AC-28:875; Tasks / T27:1021, T28:1028, T29:1049 and their remaining-work annotations:1027,1048,1083
EVIDENCE: The 2026-11-23 revision exempts GetSecretValue from native acceptance in the summary, service table and task descriptions. However, the AC-28 proof still requires every one of the 12 requests to succeed against AWS natively on every matrix target. The remaining-work annotations also continue listing GetSecretValue as outstanding native work. Following the revised tasks cannot satisfy the unchanged proof.
PROPOSAL: Apply the owner's GetSecretValue exemption consistently to the AC-28 proof and remaining-work lists, retaining its fixture and client-test requirements.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:126-129; Design / Migration, performance and release boundaries:821-825; Acceptance Criteria / AC-21; Test Plan / AC-21:869; Tasks / T28 cancelled-upgrade finding, T63 and T64:1121-1122
EVIDENCE: The new upgrade proof cancels at the Restart Manager prompt and injects a custom-action failure without specifying its position. Microsoft documents that the [Restart Manager dialog](https://learn.microsoft.com/en-us/windows/win32/msi/msirmfilesinuse-dialog) appears during InstallValidate. Package.wxs:33-36 removes the prior product after InstallInitialize. Prompt cancellation therefore precedes that removal, while an early injected failure could do the same. Both checks could pass without exercising the rollback after product removal that the recorded defect concerns.
PROPOSAL: Require the injected failure after the prior product has been removed and before transaction completion, with installer-log evidence confirming that sequence. Include cancellation after mutation if cancellation rollback is also claimed.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:55-56,93-102; Design / Behavior, identity and local state:525-531; Design / Windows and Linux parity with the macOS interface; Acceptance Criteria / AC-16 and AC-29; Test Plan / AC-16 and AC-29; Tasks / T17, T22, T57, T28 and T29
EVIDENCE: The design requires Zen in both browser modes and explicitly forbids omitting a required integration through capability refusal. T57 is checked complete, but HelperRuntime.swift:526-534 always refuses Apply Browser Setup, even after successful browser preflight, and ShellRequests.swift:163 implements restore as an empty function. WindowsBrowserDiscovery.swift:20 and LinuxBrowserDiscovery.swift:38 pin only Chrome. The unchecked tasks provide native acceptance but assign no implementation of the missing existing-browser setup and restore behavior.
PROPOSAL: Add unchecked implementation and verification tasks for the required Zen modes, ownership, consent and restore behavior. Keep these capabilities explicitly outstanding until implemented and proven.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Acceptance Criteria / AC-29; Test Plan / AC-29:876; Tasks / T62:1114-1119
EVIDENCE: T62 is checked complete and requires exercising each new control natively on all three targets. Its annotation explicitly excludes authorization, recovery, replacement, password-copy and browser controls, Linux text and picker interaction, and Ubuntu file pickers. The AC-29 proof still requires every new control natively, and no unchecked follow-up task carries those omissions. Automated parity coverage does not establish that native requirement.
PROPOSAL: Preserve the partial results and represent the remaining native checks as unfinished work. Any reduction of the required native coverage needs an owner decision folded into the proof.

FINDING: F-05
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary:97-100; Design / Windows and Linux parity with the macOS interface:603-612; Design / DCV connection file lifetime:718-733,741-743; Design / Migration, performance and release boundaries:764-768
EVIDENCE: These passages describe earlier behavior as current: missing parity commands, a five-second helper window without quit cleanup, a platform-independent missing-Viewer message, and release creation after the macOS build. The reviewed tree has the expanded command table at HelperRuntime.swift:156-234, quit cleanup at lines 140-142, the 120-second window and cleanup in ShellRequests.swift:48-114, and release creation before platform jobs in release.yml:118-132. The intended behavior remains clear, so these stale descriptions do not change implementation requirements.
PROPOSAL: Label these descriptions with their historical baseline and cite that revision, or refresh them to describe the reviewed tree.

FINDING: F-06
KIND: factual
SEVERITY: nit
WHERE: Design / Migration, performance and release boundaries:759-762
EVIDENCE: The revised paragraph says workloads for macOS, Windows and Linux are committed. The scripts/perf/workloads directory contains only macos.env and selftest.env. The generic harness supports workload hooks, but Windows and Linux application workloads are absent.
PROPOSAL: State that the generic harness and macOS workload are committed, with Windows and Linux workloads remaining for the follow-up feature.


### R-32

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary:123-125; Design / AWS client:434; Acceptance Criteria / AC-12; Test Plan / AC-12:878 and AC-28:893; Tasks / T27-T29 and their remaining-work annotations:1039-1101
EVIDENCE: The revision following R-31 exempts GetSecretValue from native acceptance because no single-user workstation resolves, but AC-12's proof still requires native connections in both modes with authenticated Viewer access. The single-user path calls fetchSecretAndLaunchDCV at ConnectionStateMachine.swift:380-386, and that function retrieves the configured secret before launching Viewer at lines 481-497. Exempting the standalone AWS request does not make this remaining native proof executable with the declared targets.
PROPOSAL: Reconcile the single-user desktop proof with the exemption. If single-user native acceptance is also deferred, obtain that owner decision and name its replacement tests; otherwise identify an available, authorized target and retain this gate explicitly in the remaining-work lists.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:60-62,98-105,128-135; Scope / Included:253-256; Design / Behavior, identity and local state:531-543; Design / Windows and Linux parity with the macOS interface:615-618,642-659; Acceptance Criteria / AC-29; Test Plan / AC-16 and AC-29
EVIDENCE: The revision following R-31 explicitly defers both Zen modes and their setup and restore workflows on Windows and Linux. However, the summary still says browser support matches macOS on every platform, and Scope, the parity design and AC-29 still require every macOS action to run its shared workflow with macOS's availability rules. Keeping a control that refuses an intentionally deferred integration leaves these passages open to different interpretations of complete parity.
PROPOSAL: Carry the browser exception into the summary, Scope, parity design and AC-29. State consistently which controls remain visible but refuse the deferred capability, while preserving the complete macOS browser matrix.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design / Behavior, identity and local state:534-543; Acceptance Criteria / AC-25; Test Plan / AC-16:882 and AC-25:890; Tasks / T54, T57 and unchecked tail T63-T66
EVIDENCE: The new browser deferral requires the deferred actions to refuse with a message naming the browser capability. Restore Browser Settings currently succeeds: HelperRuntime.swift:537-540 calls ShellBrowserOpener.restore, whose body is empty at ShellRequests.swift:163, then returns success. ParityCommandTests.swift checks command presence but contains no restore-refusal test. T57 is checked complete, and the unchecked implementation tasks address only the MSI defect, leaving this newly required behavior unassigned.
PROPOSAL: Add an unfinished task and a failing helper test for Restore Browser Settings on an unsupported Zen profile. Require an actionable browser-capability refusal with no configuration change, then implement that behavior.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:131-135; Acceptance Criteria / AC-29; Test Plan / AC-29:894; Tasks / T58-T59, T62 and T66
EVIDENCE: The revision following R-31 removes native Linux text-entry and picker checks and relies on the parity and helper tests instead. Those tests do not establish the omitted interaction: linux/tests/parity_test.cpp:178-196 checks that QML contains each control ID, and lines 200-225 call the controller directly and check command names. The editor check in shell_test.cpp:180-224 loads the window and checks accessible names. None edits a text field or activates a picker and verifies its saved value. Removing an Editor.qml onEditingFinished or onActivated handler would preserve these checks while making the setting unusable.
PROPOSAL: Add Qt interaction tests for the fields and pickers whose native coverage is waived. Exercise the actual QML controls and verify their values reach the saveProfile payload and survive reload, with the missing-handler cases observed failing first.

### R-33

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter / status_description; Context / Owner summary:128-129; Acceptance Criteria / AC-18; Test Plan / AC-18:900; Tasks / T28 remaining work:1084, T29 remaining work:1119, T65:1158
EVIDENCE: The 2026-11-23 revision permits helper and state machine tests to replace native sleep acceptance when a VM cannot suspend. The helper and portable workflow suites contain no system sleep/resume scenario. The existing wake tests at ConnectionStateMachineTests.swift:482-518 directly call handleSystemWake and belong to the macOS-only test target (Package.swift:110-145). Its only application caller is SSMConnectApp.swift:41-44; neither Windows nor Linux connects a resume event to it. The fallback can therefore pass while those clients never handle resume.
PROPOSAL: Name replacement tests and their expected outcomes for desktop, web and editor transports after simulated sleep and resume. Add unfinished tasks covering the relevant helper and platform event paths, with tests observed failing when that handling is absent.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary:66-68; Scope / supported matrix:276-278 and exclusions:291-292; Acceptance Criteria / AC-21, AC-23; Test Plan / AC-21:903; Tasks / T28:1064; Sources / owner matrix decision:1894-1896
EVIDENCE: The document declares Windows 11 x64 without a minimum release. Package.wxs:47-52 refuses installations before Windows 11 24H2, Write-ReleaseMetadata.ps1:73 gives WinGet the same build-26100 minimum, and SSMConnect.App.csproj:5-6 declares that platform minimum. README.md:89 also promises only 24H2 or later. Acceptance on the newer sandbox can pass while earlier Windows 11 versions within the document's stated matrix are refused.
PROPOSAL: Raise an owner question deciding whether Windows support starts at 24H2 or includes earlier Windows 11 releases. Carry the answer into the matrix, summary and acceptance checks; retaining earlier releases also needs unfinished implementation and validation tasks.

### R-34

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:128-129,143-145; Design / Behavior, identity and local state:596-608; Acceptance Criteria / AC-18; Test Plan / AC-18; Tasks / T28 and T29 remaining sleep work, T65, T70-T75
EVIDENCE: The revision addressing R-33 F-01 adds desktop health-check tests and shell resume-event tests, but Windows sleep acceptance rests entirely on those tests. None exercises web transport loss or editor lease expiry and recovery across simulated sleep. These use separate paths: WebForwardsStateMachine.swift:230-240 reacts to transport exit, and RemoteDevelopmentStateMachine.swift:412-439 processes lease-bound recovery requests. Their existing recovery suites remain in the macOS-only SSMConnectKitTests target (Package.swift:142-158). The proposed desktop and event tests could all pass while Windows web or editor sleep handling is broken.
PROPOSAL: Define the expected web and editor outcomes after simulated sleep and name portable or helper checks establishing them. Add unfinished tasks for any missing checks, covering transport loss and elapsed lease validity without requiring additional native sleep support.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Design / Windows and Linux parity with the macOS interface:720-739; Tasks / T58 correction
EVIDENCE: Design calls Disconnect during a connect a macOS control that interrupts work in progress. MenuContentView.swift:94-103 offers Disconnect only while connected. T58's correction explicitly acknowledges this and says the Windows and Linux trays now follow that availability rule. The inventory and detailed availability requirements establish the intended behavior, so the stale description changes neither implementation nor proof.
PROPOSAL: Remove the claim that macOS offers Disconnect during a connect. Describe the shell's cancellation handling as a defensive protocol path while retaining macOS's connected-only control availability.

### R-35

NO FINDINGS

### R-36

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter / status_description; Context / Owner summary:129-140; Design / Migration, performance and release boundaries:899-915; Acceptance Criteria / AC-21; Test Plan / AC-21:959; Tasks / T77:1216
EVIDENCE: This revision moves the injected upgrade failure before RegisterUser. The summary explicitly identifies failure after the new version registers as leaving its registration behind, but neither the revised proof nor T77 exercises that case. Moving RemoveExistingProducts after InstallFinalize protects the prior product from early removal; it does not establish recovery if the new product registers and the transaction subsequently fails. Microsoft's [suggested sequence](https://learn.microsoft.com/en-us/windows/win32/msi/suggested-installexecutesequence) places registration and publishing before transaction completion, and its [error reference](https://learn.microsoft.com/en-us/windows/win32/msi/windows-installer-error-messages) includes publishing failures. Having no custom action in that interval does not establish that it cannot fail. The proposed checks can therefore pass while leaving the document's admitted registration problem unresolved.
PROPOSAL: Add a failure check after the new product registers and before transaction completion, verifying registration, the next upgrade and final uninstall from the signed-in session. If that case cannot be recovered automatically, raise an owner question defining its supported recovery and reconcile the summary, design, proof and task with that decision.

### R-37

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary:141-144; Design / Migration, performance and release boundaries:902-919; Acceptance Criteria / AC-21; Test Plan / AC-21; Tasks / T80; Sources / Microsoft troubleshooter
EVIDENCE: The revision responding to R-36 selects Microsoft's troubleshooter as recovery for stale product registration. Design says it removes the entry and permits installation again. Sources explicitly says this recovery has not been exercised. The [Microsoft page](https://support.microsoft.com/en-us/windows/deployment/install-upgrade/fix-problems-that-block-programs-from-being-installed-or-removed) places that downloadable troubleshooter under Windows 10 and gives different guidance for Windows 11. Presence of msdt.exe does not establish that the tool repairs this failure on the supported Windows 11 matrix. The AC-21 proof and T80 check only that the guide names the tool, so both can pass while recovery remains unusable.
PROPOSAL: Add a native scenario starting with the known stale-registration state, apply the documented recovery, and verify the prior installation remains usable, a subsequent upgrade succeeds, and final uninstall leaves no program files or product registration. Describe the troubleshooter as proposed recovery until that check establishes it works.

### R-38

FINDING: F-01
KIND: factual
SEVERITY: nit
WHERE: Frontmatter / status_description:3; Context / Owner summary:138-144; Design / Migration, performance and release boundaries:914-922; Test Plan / AC-21:966; Tasks / T78:1224
EVIDENCE: The status description says the check "proves recovery from a failed late removal". The summary and Design explicitly accept leftover files with no recovery claimed, while AC-21's proof and T78 verify the new installation works and report the prior installation's remaining registration and files. The revision responding to R-37 removes the recovery claim from the detailed design but leaves it in the status description. The detailed requirements establish the intended behavior, so this mismatch changes neither implementation nor proof.
PROPOSAL: Describe the late-removal check as verifying the new installation remains usable and recording the known residue, without claiming recovery.

### R-39

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Acceptance Criteria / AC-18:952; Test Plan / AC-18:976; Scope / Not included:331-336; Context / Owner summary:161-164; Frontmatter / status_description:3; Tasks / T27:1134
EVIDENCE: The revision has two effects that go beyond the owner decision. First, it adds "On Windows and Linux," to the first sentence of the AC-18 row. That sentence was the only native check that also ran on macOS. The rest of the row is Linux-only ("On Linux, also ...; repeat disconnect/cancel, restart, sleep and logoff scenarios") or Windows/Linux-only (systemWake, resume events, ubuntu-sandbox and w11-sandbox). AC-18 still requires macOS Disconnect, cancellation, normal app exit and sleep/logoff to leave no owned processes or reusable access, and the summary and Scope state that "a normal Quit ends them". The AC-18 proof now has no macOS step. T27 still promises "the macOS parts of the AC-12 to AC-19 ... rows" with an AC-18 evidence line, and the row defines none. A regression of the macOS quit handler (`AppQuitHandler` registration and `terminateTunnelForQuit`, `git show eb4f0bc:SSMConnectKit/Sources/SSMConnectKit/StateMachine/ConnectionStateMachine.swift:141-154`) would pass this row. Second, Scope excludes only "Ending the macOS app's plugin and ssh processes" after a force-quit or crash. AC-18's new clause excludes the whole transition: "a force-quit or crash of the macOS app is outside this feature". That also drops the "reusable unauthorized access" half for macOS, such as the temporary SSH key folder that issue #39's body says stays behind (`gh issue view 39`). Two reviewers would judge the macOS part of AC-18 differently. Both effects trace to the revision 9f19db0..f3874b8.
PROPOSAL: Keep a macOS step in the AC-18 row: Disconnect, cancel, normal Quit and logout with the desktop, web forwards and the editor active leave no plugin, ssh or proxy process. Reword AC-18's exclusion to match Scope exactly, naming each leftover the owner accepted (plugin, ssh and, if intended, the temporary key folder). Alternatively, widen Scope to match AC-18.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan / AC-26:983; Context / Owner summary:164-167; Frontmatter / status_description:3; Design / Behavior, identity and local state:576-583
EVIDENCE: The new AC-26 row runs in the owner's account and backs up "SSM Connect's preferences, Application Support folders, `~/.ssh/config` and the current app" to restore them byte-identical. The same row must exercise "browser routing and ownership records (`BrowserBootstrap`)", and macOS keeps Zen in Use My Browser mode (Design:576-579). In that mode the writers modify the user's own Zen profile, outside SSM Connect's folders: `FirefoxProxySetup.restoreUnlocked` rewrites `prefs.js` and `user.js` at `routing.profilePath` (SSMConnectKit/Sources/SSMConnectMacOS/FirefoxProxySetup.swift:236-260), and `BrowserBootstrap` reads `ssm-connect-routing.json` inside that profile (SSMConnectKit/Sources/SSMConnectMacOS/BrowserBootstrap.swift:174-176). None of this is on the backup list. If the restore behavior under test misbehaves, the owner's real browser proxy settings stay changed. Restoring the preferences by copying the plist is also unreliable while cfprefsd caches the domain and flushes it asynchronously, as the repository itself notes (SSMConnectKit/Sources/SSMConnectWorkflow/KeyValueStoring.swift:5-9). A byte comparison can pass and the next launch can still see the test values. Two executors would back up and restore different sets. This traces to the revision that replaced the isolated account.
PROPOSAL: Add the routed Zen profile's `prefs.js`, `user.js` and `ssm-connect-routing.json` to the backup and restore list, or state that AC-26 uses a scratch Zen profile. Require the preferences domain to be restored with the app quit and through `defaults import` (or after cfprefsd has released the domain), then compared again after a relaunch.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary:95-98, 161-164; Scope / Not included:332-333; Tasks / T27:1135-1140
EVIDENCE: The summary says "After the macOS native acceptance (T27)" and "a force-quit macOS app leaves its plugin and ssh running, exactly as the current release does". Scope says that, like the current release, the app "leaves those children running after a `kill -9`". T27 is unticked, and its progress (1135-1140) still lists "the macOS parts of the AC-12 to AC-19 and AC-25 rows" as remaining. It records no `kill -9` observation on either 0.7.1 or the refactored build. The progress paragraph at 95-98 also mentions native acceptance only on Windows and Linux. The baseline code is consistent with the claim, because children are signalled only from the quit handler (`git show eb4f0bc:SSMConnectKit/Sources/SSMConnectKit/StateMachine/ConnectionStateMachine.swift:141-154`). Still, Context gives the claim no citation, and the summary presents T27 as finished. Issue #39 describes the observation, so this mismatch changes nothing built.
PROPOSAL: Record the kill -9 observation for both builds as a T27 progress line, cite it or the quit-handler lines from the summary and Scope, and describe T27 as in progress.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Tasks / T80:1250-1251; README.md:96-98
EVIDENCE: T80's evidence, added in this revision, records that the README now says "If an upgrade fails, the version you had keeps working". Design:930-932 states that a failure while the prior version is being removed "leaves the new version installed and working". T78's evidence observed exactly this: the upgrade exited 1603 with the new version installed and registered. In that case it is not the previous version that keeps working. The AC-21 row checks only that the guide asks users to report a refused upgrade, so the proof is unaffected.
PROPOSAL: Reword the README sentence to "If an upgrade fails, SSM Connect stays usable", or name both outcomes, and align T80's wording.

### R-40

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan / AC-18:979; Acceptance Criteria / AC-18:955; Context / Owner summary:166-168; Frontmatter / status_description:3; Tasks / T27:1137, 1143
EVIDENCE: The revised AC-18 row now says "macOS cancellation and logout rest on the connection state machine tests". `SSMConnectKit/Tests/SSMConnectKitTests/StateMachine/ConnectionStateMachineTests.swift` (655 lines) has no test for either transition. Its only teardown case is "disconnect tears down and returns to disconnected" (line 523), which disconnects from `.connected`: it is not a cancel during connecting, and it does not quit. Nothing in the test tree calls the macOS quit path that logout takes (`AppDelegate.applicationWillTerminate` -> `AppQuitHandler.shared.runShutdown()`, `SSMConnectKit/Sources/SSMConnectMacOS/AppDelegate.swift:33`), and nothing calls `ConnectionStateMachine.terminateTunnelForQuit` (`SSMConnectKit/Sources/SSMConnectWorkflow/ConnectionStateMachine.swift:131-141`). `grep -rn "terminateTunnelForQuit\|runShutdown" SSMConnectKit/Tests` finds only `WebForwardsStateMachineTests.swift:87` and the remote development `terminateForQuit` calls. The nearest cancel test, "Cancelling a connect tears the connection down" (`Tests/SSMConnectHelperTests/HelperCommandTests.swift:429`), drives the helper path, not the in-process macOS composition. The named proof therefore passes whatever macOS cancellation or logout does, and a T27 executor has no test to cite for those AC-18 evidence lines. The macOS part of the row is also silent on sleep, which AC-18 covers ("supported sleep/logoff transitions"). The wake cases at ConnectionStateMachineTests.swift:482 and 506 exist, but the row never says macOS sleep rests on them. The status description still says cancel and logout "stay in AC-18" without saying how they are proved. This traces to dce39cb, which narrowed the native macOS step after e86e26b had kept cancel and logout in it. The owner's decision assumes tests that do not exist.
PROPOSAL: Name the exact tests that establish macOS cancellation, logout (the quit handler ending the desktop plugin, web forwards ssh and editor work) and sleep. Where no test exists, add a failing-first task, for example a ConnectionStateMachine test that a cancel during connecting and a `runShutdown` with a live tunnel PID each end the plugin. Otherwise put cancellation and logout back in the native macOS step.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan / AC-26:986; Context / Owner summary:164-167
EVIDENCE: The row requires the preferences to be "restored byte-identical afterwards", and also requires the preferences domain to be "restored with the app quit through `defaults import` and compared again after a relaunch". After `defaults import`, cfprefsd writes the on-disk plist with its own serialization and on its own schedule (the repository notes this asynchronous flush at `SSMConnectKit/Sources/SSMConnectWorkflow/KeyValueStoring.swift:5-9`). A correct restore can therefore leave a file whose bytes differ from the backup, while its contents are the same. The row does not say what "compared again" compares: the plist file's bytes, `defaults export` output, or the decoded keys. It also does not say which app is relaunched, or whether keys that a launch legitimately writes are allowed. One executor would byte-compare `~/Library/Preferences/<domain>.plist` and might fail a correct restore. Another would diff `defaults export` output. This traces to e86e26b, which added the `defaults import` step in response to R-39 F-02.
PROPOSAL: Define the preferences comparison: for example, `defaults export <domain> -` converted to XML and compared with the backup's export, before and after relaunching the restored current release, with byte identity kept for the files that are copied back directly.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Scope / Not included:332-339; Context / Owner summary:95-98, 161-164; Tasks / T27:1137-1143
EVIDENCE: Scope now says the children stay running after a `kill -9` with "both builds observed in T27", and the summary says "(both observed under `kill -9`)". T27's progress lines (1138-1143) record no `kill -9` run on 0.7.1 or on the refactored build, so the citation points at evidence the document does not hold. R-39 F-03 proposed recording that observation as a T27 progress line, and this revision did not add it. The progress paragraph at 95-98 still reports native acceptance only for Windows 11, Fedora 43 and Ubuntu 24.04, although T27 has macOS progress. Issue #39 and the quit-handler citation (`git show eb4f0bc:.../ConnectionStateMachine.swift:141-154`, checked and accurate) support the claim, so nothing built changes.
PROPOSAL: Add a T27 progress line that records the `kill -9` observation on both builds (processes left, ports listening, key folder left), and mention T27's partial macOS progress in the paragraph at 95-98.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Tasks / T80:1244-1245; README.md:96-98; Design / Migration, performance and release boundaries:929-934
EVIDENCE: R-39 F-04 is still unapplied. T80's description and evidence still say the README tells users "a failed upgrade keeps the previous version working", and README.md:96 still reads "If an upgrade fails, the version you had keeps working". Design:932-934 says a failure while the prior version is being removed "leaves the new version installed and working", and T78's evidence observed that outcome. e86e26b applied R-39's should-fix findings to the baseline without fixing this nit of the same pass, which the nit rule in the pinned feature-documents standard requires. The AC-21 row checks only that the guide asks users to report a refused upgrade, so no proof changes.
PROPOSAL: Reword the README sentence to say that SSM Connect stays usable after a failed upgrade (or name both outcomes), and align T80's description and evidence.

### R-41

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Tasks / T81:1247; Test Plan / AC-18:979
EVIDENCE: T81 names only `ConnectionStateMachineTests.swift` and asks for a test that "`AppQuitHandler.runShutdown` with a connected desktop and active web forwards ends the plugin and the ssh process". Neither state machine can be given its own quit handler. `ConnectionStateMachine` registers its teardown only on the process-wide singleton (`SSMConnectWorkflow/ConnectionStateMachine.swift:131`, `AppQuitHandler.shared.register`), and so does `WebForwardsStateMachine` (`WebForwardsStateMachine.swift:65`). So the test has to call `AppQuitHandler.shared.runShutdown()` inside the SSMConnectKitTests bundle. That call also runs the registered handlers of every live machine, profile store and authorization session that suites running at the same time have created. No suite there is `.serialized` apart from the disabled live suite (`LiveClientFlowsTests.swift:13`). The existing builders, `makeMachine` (`ConnectionStateMachineTests.swift:14-48`) and the web forwards `machine(...)`, go through the macOS convenience inits (`SSMConnectKit/App/MacOSWorkflow.swift:89`, `:138`), which inject `WorkflowPlatform.macOS`. That platform's `terminateChildProcess` sends a real `kill(pid, SIGTERM)` and then `SIGKILL` (`MacOSWorkflow.swift:20-26`), and `MockTunnelHandle.processIdentifier` is 4242 (`SSMConnectWorkflow/TunnelMocks.swift:79`). A test built the usual way would therefore signal whatever process holds PID 4242 on the Mac and observe nothing, because `terminateTunnelForQuit` signals the PID directly and never calls `handle.terminate()`, so `terminateCount` stays 0 (`ConnectionStateMachine.swift:136-141`). One implementer adds an injectable quit handler to both state machines, a source change outside T81's single named file. Another calls `.shared` with a recording platform through the package designated init (`ConnectionStateMachine.swift:89`) and accepts interference with other suites. Traces to f467d4f, which added T81.
PROPOSAL: Name the seam in T81. Either add an injected `AppQuitHandler` to `ConnectionStateMachine` and `WebForwardsStateMachine` (and list those files and a source task), or build both machines through their package designated inits with a recording `WorkflowPlatform` in a `.serialized` suite. Say that the test never uses the `WorkflowPlatform.macOS` builders for the quit case.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan / AC-18:979; Tasks / T81:1247; Frontmatter / status_description:3; Design / Windows and Linux parity with the macOS interface:761-765
EVIDENCE: The row now says "macOS cancellation ... rest on ... T81: a Disconnect while connecting ends the plugin it started". macOS offers no Disconnect while connecting. Design:763-764 says so ("macOS offers Disconnect only while connected (`MenuContentView.swift:94-103`)"). The primary action is disabled and does nothing in every connecting state (`SSMConnectWorkflow/ConnectionStateMachine+Menu.swift:17-21`, `:38-43`). On macOS, `disconnect()` during a connect is reached only by a profile change (`ConnectionStateMachine.swift:158-161`). The macOS controls that do cancel work in progress are the ones Design:761-763 lists (Cancel Recovery, Cancel Replacement Recovery, Cancel Forwarding Recovery, Stop Remote Access, Restore Editor Setup), plus Turn Off Web Forwards while starting (`MenuContentView.swift:199-201`). The AC-18 row names no proof for any of them on macOS. Tests that could be named exist: `EditorWorkspaceRecoveryTests.swift:246` (stop and `cancelRecovery`) and `WebForwardsStateMachineTests.swift:320-343` (cancelling forwarding recovery). The row as written passes even if a macOS web forwards or editor cancel left its ssh or plugin running. Traces to f467d4f.
PROPOSAL: Say which macOS cancellations AC-18 covers. Name the existing web forwards and editor cancel tests, or add failing-first cases that check that the ssh or plugin process ends. Describe the desktop case as the profile-change path that macOS actually reaches.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan / AC-18:979; Tasks / T65:1270, T70:1256
EVIDENCE: The row now says macOS sleep "rests on the existing wake cases there (a dead tunnel reconnects, a healthy one is left alone)". Windows sleep already rests on the matching helper tests. AC-18's end state is that sleep leaves "no unintended owned local processes". The dead-tunnel case, `wakeDeadTunnelReconnects` (`ConnectionStateMachineTests.swift:482-503`), asserts only `startCount == 2`, `launchCount == 2` and `.connected`. It never checks that the first handle was terminated, although the source says the zombie plugin "survives sleep" (`ConnectionStateMachine.swift:181-185`). The helper case `ParityCommandTests.swift:167-180` likewise asserts only two connects and the log line. A reconnect that left the old plugin running would pass both tests, and for macOS and Windows sleep these tests are the only proof. The macOS sentence traces to f467d4f; the Windows reliance predates it.
PROPOSAL: In the AC-18 row and the tests it names, require the dead-tunnel wake case to show that the original tunnel's process was ended before or when the replacement started, for example the first handle's terminate count or a recorded `terminateChildProcess`, on macOS and in the helper.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan / AC-26:986; Context / Owner summary:164-167; Frontmatter / status_description:3
EVIDENCE: The row now requires the preferences domain to equal the backup's `defaults export` "key by key and value by value ... after the restored current release relaunches". R-40 F-02 also asked "whether keys that a launch legitimately writes are allowed", and that part is still open. The same row requires a representative "editor recovery intent" in the backed-up state. On an explicit launch, the current release starts editor recovery from that intent when remote development is enabled (`git show eb4f0bc:SSMConnectKit/Sources/SSMConnectKit/StateMachine/RemoteDevelopmentStateMachine.swift:145-151`). On success it rewrites `ssmconnect.editorRecovery.v1` through `remember` (same file, line 337). With automatic connect on, it also connects at launch and writes instance IDs (`ConnectionStateMachine.swift:168-176`, `InstanceIdStore.swift:26`). The recovery document is a `Data` value that holds `[String: EditorRecoveryIntent]` encoded by `JSONEncoder` without sorted keys (eb4f0bc `EditorRecoveryStore.swift:39`, `:75`). With two or more intents, a rewrite can produce different bytes, and therefore a different exported value, even though it decodes the same. One executor relaunches as a login item or with remote development off and passes. Another opens the app explicitly and may fail a correct restore. The relaunch also makes live AWS calls in the owner's account, which the row does not mention. Traces to f467d4f.
PROPOSAL: State how the restored release is relaunched (for example as a login item so editor recovery and auto-connect do not run, or with both off in the restored state). Alternatively, define which launch-written keys may differ and compare `Data` values holding JSON by their decoded content.

FINDING: F-05
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary:161-168; Frontmatter / status_description:3
EVIDENCE: The summary still says AC-26 runs "with full backups, a scratch Zen profile and a byte-identical restore" (lines 165-166). After f467d4f, the AC-26 row makes only the copied-back files byte-identical and compares the preferences domain as `defaults export` key by key. The summary still ends at "A normal Quit and Disconnect on macOS stay inside AC-18's native proof (owner decision after review R-39)". It does not record the decisions after R-40: cancel and logout rest on new T81 tests, macOS sleep rests on the existing wake cases, and preferences are compared decoded. f467d4f updated status_description with these decisions but not the summary. R-40 F-01 and F-02 both named the Owner summary in their WHERE.
PROPOSAL: Reword lines 164-168 to say the files are restored byte-identical and the preferences domain is compared through `defaults export`, and add one sentence on how macOS cancel, logout and sleep are proved (owner decision after review R-40).

### R-42

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan / AC-18:983; Context / Owner summary:169-172; Design / Windows and Linux parity with the macOS interface:761-763
EVIDENCE: The AC-18 row says "Stop Remote Access ending editor access rests on `EditorWorkspaceRecoveryTests` ("UPGRADE-05: A stopped profile cannot be revived by a stale helper request")". That test (`SSMConnectKit/Tests/SSMConnectKitTests/Tunnel/EditorWorkspaceRecoveryTests.swift:325-338`) asserts only three things after `stop()`: no further authorization call, `!isActive`, and a forgotten recovery intent. It never checks that the lease file or the key is removed. Those removals are what `stop()` does to end access (`SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:214-242`), and AC-18's end state is "no ... reusable unauthorized access". An implementation that forgot the intent but left the lease on disk would pass the cited test. A test that does check this already exists: `EditorLeaseContinuationTests.swift:308-347` (LEASE-05, `stop` and `quit` cases), which expects the lease file to be gone. R-41 F-02 asked the row to name the macOS cancellations it covers. 81341b5 added the profile change, Turn Off Web Forwards and Stop Remote Access, but the row still names no macOS proof for Cancel Recovery, Cancel Replacement Recovery or Restore Editor Setup. Design:761-763 lists all three as controls that interrupt work in progress, and `cancelRecovery()` is at `RemoteDevelopmentStateMachine.swift:159-168`. `EditorWorkspaceRecoveryTests.swift:235-256` (REBUILD-09 and UPGRADE-05, Cancel and Stop during a readiness wait) covers the first two. Cancel Forwarding Recovery calls the same `webForwards.stop()` as Turn Off (`MenuContentView.swift:197`). The Owner summary also says "macOS cancellation, logout and sleep rest on new failing-first tests", but the row rests Stop Remote Access on an existing test. Traces to 81341b5, which chose the UPGRADE-05 test.
PROPOSAL: Name LEASE-05 (stop case) alongside or instead of the UPGRADE-05 test for Stop Remote Access, and name REBUILD-09 for Cancel Recovery and Cancel Replacement Recovery. Either name a test for Restore Editor Setup or say it shares Stop's path. Reword the summary to say that macOS cancellation rests on new and existing tests.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Tasks / T81:1251; Test Plan / AC-18:983
EVIDENCE: T81's helper case ("a wake with a dead tunnel ends the original tunnel before the replacement starts ... in the helper") names only `ParityCommandTests.swift`. The helper fixture builds its tunnel inline as `tunnel: MockTunnelProvider()` (`SSMConnectKit/Tests/SSMConnectHelperTests/HelperCommandTests.swift:153`) and does not keep it in `Fixture` (lines 114-126). `MockTunnelProvider.startTunnel` returns a fresh `MockTunnelHandle` without recording it (`SSMConnectWorkflow/TunnelMocks.swift:62-72`). So the helper test cannot see the first handle's `terminateCount` unless it changes `HelperCommandTests.swift` or `TunnelMocks.swift`, and T81 lists neither. The profile-change case has a similar gap. `ConnectionStateMachine.apply` cancels a connect only when the provider is an `AuthorizationSession` (`ConnectionStateMachine.swift:157-162`), and otherwise returns at `guard state == .disconnected`. `makeMachine` defaults to `MockAuthProvider` (`ConnectionStateMachineTests.swift:15`), so that case needs a real `AuthorizationSession`, as `AuthorizationSessionTests.swift:313` uses. macOS always passes one (`SSMConnect/App/SSMConnectApp.swift:23`). T81 also lists `ConnectionStateMachine.swift` as a source change, so an implementer must not "fix" `apply` to make the test pass. Careful implementers would still build the same thing.
PROPOSAL: Add the helper fixture file (or `TunnelMocks.swift`) to T81's file list, and say that the profile-change case uses an `AuthorizationSession` provider and leaves `apply` unchanged.

### R-43

FINDING: F-01
KIND: factual
SEVERITY: nit
WHERE: Test Plan / AC-18:984; Context / Owner summary:169-173
EVIDENCE: The fixes for R-42 hold up. LEASE-05's stop case expects the lease file to be gone (`SSMConnectKit/Tests/SSMConnectKitTests/Tunnel/EditorLeaseContinuationTests.swift:308-347`). `restoreSetup()` calls `stopAll()` (`SSMConnectKit/Sources/SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:125-129`), and quit takes the same function (`:222`). The helper fixture keeps a `MockTunnelProvider` whose `startResult` can hand back handles the test holds (`SSMConnectWorkflow/TunnelMocks.swift:55-72`), so T81's file list is now enough. Two smaller mismatches remain, both added by 91039cf and 5aa1048. (1) The row rests Cancel Replacement Recovery on the test "REBUILD-09 and UPGRADE-05: Cancel and Stop cannot recreate access during a readiness wait" (`EditorWorkspaceRecoveryTests.swift:235-256`). That test cancels while a recovery task is waiting and never has a replacement pending. macOS shows Cancel Replacement Recovery only when `pendingReplacement` is set (`SSMConnectUI/MenuContentView.swift:124-134`). By then the recovery task has already thrown `replacementApprovalRequired` and ended (`RemoteDevelopmentStateMachine.swift:378-382`). So the cited test would still pass if `cancelRecovery()` stopped clearing the replacement. The test that does exercise the shared `cancelRecovery()` in that state is `ParityCommandTests.swift:95-109` ("With no command running, cancelEditorRecovery clears a replacement waiting for review"), through `HelperRuntime.swift:187-188`. (2) Restore calls `stopAll()` with `removingKeysNow: false`, while quit calls `stopAll(removingKeysNow: true)`. LEASE-05's quit case checks that the key is removed at once (`EditorLeaseContinuationTests.swift:345-346`), but Restore removes it after a one-second delay, as Stop does (`RemoteDevelopmentStateMachine.swift:242-243`). Only the lease-file part of the quit case carries over to Restore. Neither gap changes anything built: the function is shared, and while a replacement waits for review, no process or new grant exists for AC-18 to end.
PROPOSAL: For Cancel Replacement Recovery, name `ParityCommandTests` ("cancelEditorRecovery clears a replacement waiting for review") alongside or instead of the readiness-wait test. Say that Restore shares quit's lease removal through `stopAll`, but removes the key after a delay, as Stop does.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Frontmatter / status_description:3; Context / Owner summary:169-173; Test Plan / AC-18:984
EVIDENCE: status_description still says that cancellation, logout and sleep rest "on new tests (T81)". After 91039cf, the AC-18 row rests the macOS editor controls (Stop Remote Access, Restore Editor Setup, Cancel Recovery, Cancel Replacement Recovery) on existing tests, and the Owner summary now adds "and on the existing editor stop, restore and cancel tests". 91039cf updated the summary but not status_description. R-41 F-02 and F-05 both named status_description in their WHERE. The Test Plan row is authoritative, so no proof changes.
PROPOSAL: Reword status_description to say that macOS cancellation, logout and sleep rest on the new T81 tests and on the existing editor tests.

### R-44

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: Ran in a scratch export of 3ed75d1: `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok" (exit 0); `scripts/linux/test-in-containers.sh noble` passed 123 tests in 15 suites (helper, protocol, AWS ports, Linux adapters) in swift:6.4.2-noble; a grep of the 4,457 non-test lines of C#, C++ and header source under windows/ and linux/ found no AWS endpoint, signing or AWS operation call, only help and project URLs; HelperComposition.swift and MacOSWorkflow.swift both compose the same SSMConnectWorkflow state machines and SSMConnectAWS services. Limitations: the native drive-throughs (T20, T25, T27, T61) and the macOS package suite (381 tests) are recorded but were not observed in this review. The T31 shell inspection cited in the evidence line (2,327 lines) predates 12 later shell commits (see F-03).

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Inspected the evidence line and T27, T28, T29 records at 3ed75d1. The Test Plan row requires readiness failure and retry, agent rejection without shared-identity fallback, and authenticated Viewer access on each native DCV target; the evidence line records that readiness failure and agent rejection were exercised natively on no platform and that Fedora 43 has no Viewer launch. No check covers those parts. Multi-user Connect results on macOS, Windows 11 and Ubuntu 24.04 are recorded but not observed here. Single-user rests on ConnectionStateMachineTests by owner decision; those are in the macOS-only package suite, not run here.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Inspected the evidence line and task records at 3ed75d1. The row requires runs against a target with no DCV server or desktop environment, a recorded count of zero password, provisioning and Viewer operations, and a concurrent-capability repeat; the evidence line states none of these was run (every native run used the owner's DCV workstation). The helper tests that drive web forwards and the editor with fake services passed in my swift:6.4.2-noble run, which is only a subset.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: Inspected the evidence line at 3ed75d1; my swift:6.4.2-noble run passed the "Attached profile file writer" and "Helper commands" suites. The row requires v1 and v2 cross-import, a Save race and unknown-field retention; the evidence line states no test or native result records them (T11's fixtures are v1 keys). PersistedStateCompatibilityTests and the ProfileStore tests are macOS-only and were not run here. Windows has no native conflict run.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the "Client SSO provider" suite (ClientAuthProviderTests). The row requires native pending-action resume, profile change and Stop during authorization, and a check that healthy established transports keep their target and auth context; the evidence line states none of these is recorded natively, and a rejected refresh is native only on Windows. Native renewals and sign-ins are recorded but not observed here.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Linux browser preflight" and the parity test that Zen's Apply Browser Setup and Restore Browser Settings refuse naming the browser. The row requires policy and ownership refusal and transport-loss scenarios in which the private suffixes fail closed; the evidence line states none is recorded on any platform, and the Fedora 43 row did not run (no supported browser installed). Chrome and Zen native runs are recorded but not observed here.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Lease owner and build" and "Editor proxy". The row's Windows and Linux scenario (VS Code launched by SSM Connect, unsaved content, helper killed, recovery through the replacement helper), concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check are recorded natively on no platform, as the evidence line states.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the helper parts: "systemWake ends and reconnects a connected desktop whose tunnel no longer answers" (T81's assertion original.terminateCount == 1, added in b3d635c), "systemWake leaves a connected desktop whose tunnel still answers alone", and "Ending the helper cancels its commands and runs the workflows' quit work". T65 is unchecked, so the row's native Ubuntu suspend with an RTC wake alarm has no execution. T81's macOS state-machine tests, the WPF and Qt resume tests and the native kill, quit and logoff runs are recorded but not observed here. On Windows the cancel was not shown with the plugin already running.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "Linux adapters", "SSO cache writer" and "Attached profile file writer", which exercise owner-only writes and refusal of a symbolic link or another user's file under real file permissions. The native token searches and the Windows second-user denial (T27, T28, T29) are recorded but not observed here. Limitations: the native searches used the real cached tokens instead of seeded synthetic secrets; cross-user access is native only on Windows; file substitution and stale-owner or stale-generation cases rest on the adapter and lease tests, as the row allows by reporting unexecuted native cases separately.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Linux-only review host; the macOS package suite and release build could not be run. The row requires the current documented native flows; the evidence line states readiness failure, agent rejection, concurrent editor windows, dirty buffers, replacement, attached profile files, and macOS cancellation and logout were not exercised natively. The named exceptions are covered by the AWSClient parity tests, which passed here (34 tests in 8 suites in swift:6.4.2-noble).

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Inspected the evidence line and T28, T29, T63, T77, T78 and T80 records at 3ed75d1. The row's Linux steps with a running prior version (established connection kept, "updated; restart it" and "removed; quit it" refusals, the byte-identical plugin case, the replaced proxy, paused upgrades with only the helper or only the plugin replaced, a helper swapped between check and start, the forced failed .rpm and .deb install with reinstall repair), a winget install of the final MSI and the recorded artifact hashes have no execution. The Windows MSI runs are recorded but not observed here.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Inspected the evidence line and T4, T5, T44, T28 and T29 records. The full native acceptance has no Viewer launch or managed browser on Fedora 43 and no default VS Code window on Ubuntu (headless sessions), and T65's Ubuntu suspend has not run. The recorded feasibility and native runs were not observed here.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: Inspected the evidence line and the T21, T26 and T31 records. The row's Homebrew sync and installs, WinGet installs after a rerun, platform jobs finishing at the same time, and the paused older macOS run have no execution; marking a release latest ran only in the fake-gh checks. Workflow runs 44963791951 and 44973381483 are cited but were not observed here.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "Linux browser preflight" (unsupported Chrome refused naming the browser, only `--version` started), "Installation check" and "Installation check before launch" ("A missing executable or plugin is refused as removed"). CapabilityPreflightTests is macOS-only and was not run. The native refusals (Windows firewall audit with a positive-control build; Linux strace; macOS app log) are recorded but not observed here. Limitations: on Linux the native proof used strace and a plugin-in-place trace instead of the row's network namespace with a logging proxy and the STS positive-control build (see F-04).

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Inspected the evidence line and T27 records. The row requires a byte comparison of the restored app and Application Support folders, a preferences comparison right after `defaults import`, and 0.7.1 reading the build's browser routing and ownership records with its consent, conflict and restore behavior after the rollback; the evidence line states none of these is recorded. The macOS fixture tests (T11) could not be run on this host.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Helper protocol". Code inspection at 3ed75d1: the helper opens only loopback TCP probe sockets in ProcessTunnel.swift and ProcessAdapters.swift and no listener; the Linux shell's single instance uses a D-Bus name in single_instance.cpp. The row's native Linux checks (no pipe or socket, a second launch focusing the first, a helper-only kill), a native helper kill during an established transport with the shell running, and a native count of exactly one StartSession are recorded on neither platform. Windows HelperHostTests and the Linux host and containment tests were not observed here.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: not verified
EVIDENCE: Ran `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble: 34 tests in 8 suites passed (SigV4, endpoint, request, retry and error parity, clock skew, retry quota, transport). The Package.resolved files of SSMConnectKit, AWSClient and the helper spike list only swift-asn1, swift-crypto and yams; aws-sdk-swift, aws-crt-swift and smithy-swift appear only in Tools/FixtureRecorder. project.yml links only the local package. Limitations: the built-artifact inspections and the native requests were not observed here. GetCallerIdentity is not recorded natively on Fedora 43 or Ubuntu 24.04, although the multi-user connect path that ran there calls it (ConnectionStateMachine.swift ensureSessionAndLaunchMultiUser through platform.resolveUsername). GetSecretValue rests on fixtures by owner decision.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: Ran `node scripts/check-macos-parity.mjs`: "macOS parity: 107 controls, all in the inventory" (exit 0). My swift:6.4.2-noble run passed "macOS parity commands", including the cancelEditorRecovery cases with no command running and the Zen refusal. The WPF xUnit parity tests (28 of 28), the Qt parity_test and interaction tests and the T62 and T66 native passes are recorded but were not observed here. Limitations: the recorded parity_test runs are on Fedora's Qt only; on w11-sandbox launched URLs opened no browser window, so those controls' visible outcome is not established.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "On Windows and Linux the Viewer gets 120 seconds to read the connection file, and Connect does not wait for them", "Ending the helper removes a connection file still waiting for its window", "A connect removes connection files a killed helper left once their window has passed, and keeps younger ones", "A reconnect keeps the earlier connection file until its own window ends, even after the clock moves forward" and "The missing-Viewer message names this platform's own install". Limitations: the unchanged macOS launcher and message tests (39 tests, T51) and the native Ubuntu cold-start Connect (T52) are recorded but were not observed here. In T52 the Viewer started within seconds, so a Viewer that takes close to 120 s rests on the helper test.

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Tasks; Acceptance Criteria (evidence lines of AC-12, AC-13, AC-14, AC-15, AC-16, AC-17, AC-18, AC-20, AC-21, AC-23, AC-24, AC-26, AC-27, AC-28); Test Plan rows of the same criteria
EVIDENCE: At 3ed75d1, 74 tasks are ticked and only T65 is open (`grep "^- \[ \]"` in the Tasks section). The evidence lines name Test Plan steps that were never executed. No open task covers them and no criterion has a Residual line: AC-12 native readiness failure and agent rejection; AC-13 no-DCV target and zero-operation counts; AC-14 v2 cross-import, Save race and unknown fields; AC-15 native pending-action resume, profile change and Stop during authorization; AC-16 policy and ownership refusal and transport-loss fail-closed; AC-17 the Windows and Linux kill-helper editor scenario and host-key check; AC-20 the documented flows listed as not exercised; AC-21 the Linux running-prior-version, paused-upgrade and forced-failure steps, the final-MSI winget install and the hashes; AC-23 Fedora Viewer and browser; AC-24 Homebrew and WinGet installs, concurrent finish and the paused macOS run; AC-26 the byte and post-import comparisons and 0.7.1 reading the browser records; AC-27 the native Linux checks and the StartSession count; AC-28 GetCallerIdentity on Fedora and Ubuntu. T28 and T29 were ticked in 3ed75d1 although T29's scope names "each of the 12 AWS requests but GetSecretValue once against AWS on Fedora 43 and Ubuntu 24.04". After T65 these criteria have no path to met, so all_met cannot hold.
PROPOSAL: Add a task for each unexecuted Test Plan step, or have the owner decide each as a residual with its tracker or as a revised row through spec review. Then rerun the implementation review.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria evidence lines of AC-11, AC-21, AC-23, AC-24, AC-28; Tasks T28 (Remaining line), T29, T31
EVIDENCE: Commit 3ed75d1 ticks T28, T29 and T31. In the same commit the AC-11, AC-24 and AC-28 lines say "T31 is still open", AC-21 says "T28 and T29 remain open", and AC-23 says "T28 and T29 are still open". T28's Remaining line still lists the open finding T63 and sleep (T65).
PROPOSAL: Reword those evidence lines so they match the task state. Drop or update T28's Remaining line.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria evidence line of AC-11; Tasks T31 progress line
EVIDENCE: The AC-11 line cites T31's inspection of "the 2,327 lines of C# and C++ shell source". That inspection is in a44b14c (2026-11-22). Twelve later commits changed windows/src and linux/src, and at 3ed75d1 the non-test shell source is 4,457 lines (C# 2,572, .cpp 1,304, headers 581). My grep at 3ed75d1 found no AWS call or endpoint in the shells, so the conclusion still holds.
PROPOSAL: Restate the inspection against the shell source at the evidence commit, with its current size.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Acceptance Criteria evidence line of AC-25; Test Plan row AC-25
EVIDENCE: The AC-25 row requires, natively on Linux, "a network namespace whose only route is a logging proxy" and "A positive control build that sends the direct STS identity request (`STSIdentityResolver`) before refusing must make this check fail". The evidence line records strace of connect and execve instead, with a positive control that was "the trace with the plugin in place, not a build that sends the STS request before refusing". The accepted proof was therefore not executed on Linux as written.
PROPOSAL: Run the row as written on Fedora 43 and Ubuntu 24.04. Otherwise take the strace method to the owner as a spec change through spec review before relying on it.

### R-45

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: Ran in a scratch export of 312164a, whose code is identical to 3ed75d1 (cff4db0 and 312164a change only the spec): `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok" (exit 0); `scripts/linux/test-in-containers.sh noble` passed 123 tests in 15 suites in swift:6.4.2-noble; `scripts/linux/shell-tests.sh` on this Fedora 43 host (Qt 6.10.3) passed helper_host_test 13, containment 9, shell_test 15 and parity_test 7, and in the ssm-connect-shell:noble image (Qt 6.4.2, offscreen) parity_test passed 7 of 7 and shell_test 14 with the logind test skipped. A grep of the windows/src, linux/src and linux/qml sources (5,026 lines) found no AWS host, signing or AWS operation name. HelperComposition.swift composes the shared SSMConnectWorkflow machines with the SSMConnectAWS client services. Limitations: the macOS package suite (381 tests), T27's menu run and the WPF drive-throughs (T20, T61) are recorded but not observed here. Residual #40 covers the observation.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Inspected the evidence line and the T27, T28 and T29 records at 312164a. The row's native readiness failure and retry, agent rejection without a shared-identity fallback, and authenticated Viewer access on Fedora 43 have no execution on any platform. Code inspection: `ensureSessionAndLaunchMultiUser` (SSMConnectWorkflow/ConnectionStateMachine.swift:513-558) keeps the tunnel and turns any identity or agent failure into a warning, so a recorded "connected" without a Viewer, as on Fedora, does not show the multi-user path succeeded. The multi-user Connects with a Viewer on macOS, Windows 11 and Ubuntu are recorded but not observed. ConnectionStateMachineTests (single-user, by owner decision) is in the macOS-only suite and was not run. The unrun steps are listed under AC-12 in #40.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Inspected the evidence line at 312164a. No run was against a target with no DCV server or desktop, no run counted zero password, provisioning and Viewer operations, and no concurrent-capability repeat is recorded. In my swift:6.4.2-noble run the helper tests that drive web forwards and the editor with fake services passed ("Helper commands", "macOS parity commands"), a subset only. CapabilityPreflightTests is macOS-only and was not run. The unrun steps are listed under AC-13 in #40.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: Inspected the evidence line at 312164a. My swift:6.4.2-noble run passed "Attached profile file writer" and "Helper commands" (the attached file's bytes kept on delete, a duplicate given a new identity). The row's v1 and v2 cross-import, the Save race and unknown-field retention have no test or native record, and Windows has no native conflict run. PersistedStateCompatibilityTests and the ProfileStore tests are macOS-only and were not run. The unrun steps are listed under AC-14 in #40.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Client SSO provider" (ClientAuthProviderTests: cache reuse, refresh into the same file, fallback after a rejected refresh, the device grant, offline and cancelled refresh). The row's native pending-action resume, profile change and Stop during authorization, and a check that healthy established transports keep their target and authorization context have no execution; a rejected refresh is native on Windows only. The native renewals and sign-ins are recorded but not observed. The unrun steps are listed under AC-15 in #40.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Linux browser preflight", the managed-browser routing test ("The managed browser opens with the private-domain routing macOS uses, and an unsupported one is refused by name") and the Zen refusal test for Apply Browser Setup and Restore Browser Settings. The row's policy and ownership refusal and its transport-loss scenario with private suffixes failing closed have no execution on any platform, and the Fedora 43 row did not run (no supported browser). The Chrome and Zen native runs are recorded but not observed. The unrun steps are listed under AC-16 in #40.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Lease owner and build", "Editor proxy" and the helper test in which a recovery request for an expired lease starts recovery and ends with the editor active. The row's Windows and Linux scenario (VS Code launched by SSM Connect, unsaved content, helper killed, recovery through the replacement helper), concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check have no native execution on any platform. The Linux containment test "userApplicationsRunInTheirOwnTransientScopes" passed on this Fedora host. The unrun steps are listed under AC-17 in #40.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Observed: in swift:6.4.2-noble the helper tests "systemWake ends and reconnects a connected desktop whose tunnel no longer answers", "systemWake leaves a connected desktop whose tunnel still answers alone", both web-forwards sleep cases, the expired-lease recovery case, "Ending the helper cancels its commands and runs the workflows' quit work" and "A cancelled port-forward tunnel ends the plugin it started" passed; on this Fedora host "killingTheShellEndsItsHelperUnitEvenWhenTheHelperIsStopped", "stoppingTheUnitEndsEveryDescendantBeforeItReportsEmpty" and "aResumeFromSleepSendsOneSystemWake" passed. The row's native Ubuntu suspend with an RTC wake alarm has no execution; T65 was removed from Tasks in 312164a and moved to #40. T81's macOS tests, the WPF resume test and the native kill, quit and logoff runs are recorded but not observed. The unrun step is listed under AC-18 in #40.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Linux adapters", "SSO cache writer" and "Attached profile file writer" (owner-only writes, a symbolic link or another user's file refused). The row's first step, seeding synthetic secrets, was not run: the native searches (T27, T28, T29) looked only for the cached SSO access token, refresh token and client secret, so no check covers the role credentials (secret access key and session token) or the presigned GetCallerIdentity token appearing in logs, events or state (see F-01). Cross-user access is native only on Windows. The Windows second-user denial and the native permission listings are recorded but not observed.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Linux-only review host: the macOS package suite, `scripts/release.sh` and the native menu flows could not be run. The evidence line records that readiness failure, agent rejection, concurrent editor windows, dirty buffers, replacement, attached profile files, and macOS cancellation and logout were not exercised natively. The named exceptions are covered by the AWSClient parity tests, which passed here (34 tests in 8 suites in swift:6.4.2-noble, including "Retry settings in the environment and shared config change nothing", "Configured endpoint settings change nothing" and "The STS identity request makes exactly one attempt"). The unrun flows are listed under AC-20 in #40.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Inspected the evidence line and the T26, T28, T29, T63, T77, T78 and T80 records at 312164a. The row's Linux steps with a connected prior version running, the paused helper-only and plugin-only upgrades, the helper swapped between check and start, the forced failed .rpm and .deb install with reinstall repair, a winget install of the final MSI and the recorded artifact hashes have no execution. My swift:6.4.2-noble run passed "Installation check" and "Installation check before launch" (a replaced plugin refused as updated, a missing file as removed), which back the refusal messages but not the native steps. The MSI runs are recorded but not observed; I did not rebuild or install the packages. The unrun steps are listed under AC-21 in #40.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Inspected the evidence line and the T4, T5, T44, T28 and T29 records. The final native acceptance on Fedora 43 has no Viewer launch and no managed browser, and on Ubuntu VS Code ran only with `--ozone-platform=wayland` in a headless session, so the native-integration scenarios are incomplete on Linux. The feasibility and native runs are recorded but not observed. The evidence line's "Not established: T28 and T29 are done" is garbled (see F-02). The unrun scenarios are listed under AC-23 in #40.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: Ran `bash scripts/release/test-release-assets.sh`: all 12 fake-gh checks passed (release created once without the latest mark, a rerun uploads only missing assets, mark-latest converges on the newest release with a ZIP). Inspected the T21, T26 and T31 records: the row's Homebrew sync and installs, WinGet installs after a rerun, platform jobs finishing at the same time and the paused older macOS run have no execution. Workflow runs 44963791951 and 44973381483 are cited but not observed; I did not rebuild any release path. The unrun steps are listed under AC-24 in #40.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe", "Web forwards refuse a removed plugin before starting SSH" and "A missing executable or plugin is refused as removed". CapabilityPreflightTests is macOS-only and was not run. The native refusals (Windows firewall audit with an STS-first positive control, Linux strace, macOS app log) are recorded but not observed. Limitations: on Linux the native proof used strace of connect and execve with a plugin-in-place control instead of the row's network namespace with a logging proxy and the STS-first control build; the owner residualised that on #40, which lists it, so R-44 F-04 is now tracked rather than open. The macOS check read the app's own log, not an operating-system connection log.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Inspected the evidence line and the T11 and T27 records. The row's byte comparison of the restored app and Application Support folders, its preferences comparison right after `defaults import`, and 0.7.1 reading the build's browser routing and ownership records with its consent, conflict and restore behavior after the rollback are not recorded. PersistedStateCompatibilityTests (T11) is macOS-only and was not run. The unrun steps are listed under AC-26 in #40.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Observed: swift:6.4.2-noble "Helper protocol" (handshake refusal of another build, two concurrent commands each with one terminal result, cancel isolation, shutdown with one terminal result each, exit on stdin EOF); on this Fedora host helper_host_test 13 of 13 and the systemd containment tests, including "aSecondInstanceActivatesTheFirst" and the SIGSTOPped helper's unit ending with its shell. Not executed natively: on Linux the absence of a named pipe or socket, a second launch of the installed shell focusing the first and a helper-only kill; on either platform a helper kill during an established transport with the shell running and a count of exactly one StartSession. The Windows HelperHostTests are recorded but not observed. The unrun steps are listed under AC-27 in #40.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Ran `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble: 34 tests in 8 suites passed (SigV4 vectors, endpoint, request, retry and error parity, clock skew, retry quota, transport). Package.resolved of SSMConnectKit, AWSClient and the helper spike pin only swift-asn1, swift-crypto and yams; aws-sdk-swift, aws-crt-swift and smithy-swift appear only in Tools/FixtureRecorder; no source imports an SDK, CRT or Smithy module. The row's native success of each request but GetSecretValue on every matrix target lacks GetCallerIdentity on Fedora 43: the multi-user path turns an identity failure into a warning and keeps the tunnel (ConnectionStateMachine.swift:513-558), so Fedora's recorded "connected" without a Viewer does not show it succeeded; on Ubuntu the authenticated Viewer implies it. Artifact inspections and Windows and macOS runs are not observed. Listed under AC-28 in #40.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: Ran `node scripts/check-macos-parity.mjs`: "107 controls, all in the inventory" (exit 0); it failed (exit 1) with the clipboard auto-clear entry removed from a copy of the inventory, with `Button("Export Log")` added to a copy of LogView.swift, and with a `Slider` added ("unknown control type Slider"). swift:6.4.2-noble "macOS parity commands" passed. parity_test passed 7 of 7 on Fedora's Qt 6.10.3 and on Ubuntu's Qt 6.4.2 (ssm-connect-shell:noble, offscreen), and the T69 interaction test passed on both. Limitations: the WPF parity tests (28 of 28) and the T62 and T66 native passes are recorded but not observed; the controls the row exempts by owner decision rest on the parity and helper tests; on w11-sandbox launched URLs opened no browser window.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "On Windows and Linux the Viewer gets 120 seconds to read the connection file, and Connect does not wait for them", "Ending the helper removes a connection file still waiting for its window", "A connect removes connection files a killed helper left once their window has passed, and keeps younger ones", "A reconnect keeps the earlier connection file until its own window ends, even after the clock moves forward" and "The missing-Viewer message names this platform's own install". Code: ShellRequests.swift:48 sets 120 s, and SSMConnectMacOS/DCVLauncher.swift:28 keeps 5 s. Limitations: the macOS launcher and message tests (T51) and the native Ubuntu cold-start Connect (T52) are recorded but not observed; in T52 the Viewer started within seconds, so a Viewer near 120 s rests on the helper test.

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Acceptance Criteria / AC-19 evidence line; Test Plan / AC-19; Tasks / T27, T28 and T29 secrets and permissions records; residual tracker #40
EVIDENCE: The AC-19 row starts with "Seed synthetic secrets, then inspect profiles, state/events, logs and temp artifacts". The native searches instead looked for the real cached tokens, and each names only three values: "none of the cached access token, refresh token or client secret" (T27, T28 and T29). The role credentials from GetRoleCredentials (secret access key and session token), which the helper and proxy hold in memory, and the presigned GetCallerIdentity token that `identityToken` mints for the agent and the DCV file (HelperComposition.swift:96-101, ConnectionStateMachine.swift:546-553 and 573), were never searched for. A build that logged role credentials or the presigned URL would pass every recorded search. #40, the residual on AC-19, lists AC-19 only under checks that "ran but were not observed" and names none of these gaps, nor Linux and macOS cross-user access. So closing #40 as written would not run them.
PROPOSAL: Add AC-19's unrun parts to #40: a search for seeded or real role credentials and the presigned identity token in logs, events, state and temporary files, and cross-user access on Linux and macOS. Or record the owner's decision that the three-token search is enough.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria / evidence lines of AC-11, AC-18, AC-21, AC-23, AC-24, AC-28; Tasks / preamble, T28 Remaining line, T29 evidence and Remaining line
EVIDENCE: 312164a replaced "still open" with "done" in place. That leaves "Not established:" (AC-11, AC-24, AC-28), "Not established: T28 and T29 are done (T65's Ubuntu suspend, and GetSecretValue by owner decision)" (AC-23) and a trailing "T28 and T29 are done." inside AC-21's "Not established" part. The same commit deleted T65 from Tasks, but AC-18 ("T65 has not run"), AC-23, T28's Remaining line and T29's evidence and Remaining lines still cite T65. The Tasks preamble records every other dropped or split task (T1, T2, T3, T30, T34, T64) but not T65. T28's Remaining line also still lists "the open finding above (T63)", although T63 and T77 are done; R-44 F-02 asked to drop or update that line.
PROPOSAL: Reword those evidence lines so the "Not established" part lists only what was not established. Add T65 to the dropped tasks in the Tasks preamble with its move to #40, and update T28's and T29's Remaining lines.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary:95-98; Frontmatter / status_description
EVIDENCE: The Owner summary still says "No acceptance criterion is ticked yet." and does not mention the owner's decision of 2026-11-24 that every criterion ships unticked with `Residual: #40`. That decision is the main change since the last accepted scope and determines what "complete" will mean. status_description states it; the summary does not.
PROPOSAL: Add one sentence to the Owner summary: every criterion carries a residual on #40 for its unrun or unobserved native checks, by owner decision of 2026-11-24.

### R-46

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: Ran at 32acbbb in /tmp/ssm-impl-review3 (code identical to 3ed75d1; 28cb80c and 32acbbb change only the spec): `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok" (exit 0). `scripts/linux/test-in-containers.sh noble` passed 123 tests in 15 suites in swift:6.4.2-noble on its second run; its first run, made while a Qt build ran beside it, failed one timing test (see F-02). `scripts/linux/shell-tests.sh` on this Fedora 43 host passed helper_host_test 13, containment 9, shell_test 15 and parity_test 7. In ssm-connect-shell:noble (Qt 6.4, offscreen) parity_test passed 7 of 7 and shell_test passed 14, with the logind test skipped. A grep of the non-test sources under windows/src, linux/src and linux/qml (5,147 lines) found no AWS host, x-amz header, SigV4 code or AWS operation name. Limitations: the macOS package suite (381 tests), T27's menu run and the WPF drive-throughs (T20, T61) are recorded, but I did not observe them. The evidence line says no single drive-through runs macOS and a Windows or Linux shell together, and #40 does not list that gap (see F-01).

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Read the evidence line and the T27, T28 and T29 records at 32acbbb. Three steps of the row never ran on any platform: native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43. Single-user mode rests on ConnectionStateMachineTests by owner decision, and that suite is macOS-only, so I could not run it on this Linux host. The recorded multi-user Connects with a Viewer (macOS, Windows 11, Ubuntu) were not observed by me. #40 lists the unrun steps under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Read the evidence line at 32acbbb. No run used a target with no DCV server or desktop, no run counted zero password, provisioning and Viewer operations, and no concurrent-capability repeat is recorded. The headless flows ran from a client without a Viewer only on macOS and Fedora. In my swift:6.4.2-noble run, the helper tests that drive web forwards and the editor with fake services passed ("Helper commands", "macOS parity commands"), which covers only part of the row. CapabilityPreflightTests is macOS-only and I did not run it. #40 lists the no-DCV target, the zero counts and the concurrent repeat under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Attached profile file writer" and "Helper commands", which keep the attached file's bytes on delete and give a duplicate a new identity. Nothing tests or records natively the row's v1 and v2 cross-import, the Save race or unknown-field retention. Windows has no native conflict run. PersistedStateCompatibilityTests and the ProfileStore tests are macOS-only and I did not run them. #40 lists the unrun steps under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Client SSO provider" (ClientAuthProviderTests). It covers cache reuse, refresh into the same file, fallback after a rejected refresh and the device grant. These row steps never ran natively: pending-action resume, a profile change and Stop during authorization, and a check that healthy established transports keep their target and authorization context. The native renewals and sign-ins are recorded, but I did not observe them. #40 lists the unrun steps under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed three tests: "Linux browser preflight", the managed-browser routing test, and the Zen refusal for Apply Browser Setup and Restore Browser Settings. Two row steps never ran on any platform: policy and ownership refusal, and the transport-loss scenario in which private suffixes must fail closed. The Fedora 43 row did not run because no supported browser is installed there. I did not observe the recorded Chrome and Zen native runs. #40 lists the unrun steps under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Lease owner and build", "Editor proxy" and the helper test in which an expired lease's recovery request ends with the editor active. On this Fedora host, "userApplicationsRunInTheirOwnTransientScopes" passed. None of these row steps ran natively on any platform: the Windows and Linux scenario (VS Code launched by SSM Connect, unsaved content, helper killed, recovery through the replacement helper), concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority, and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Observed in swift:6.4.2-noble: both systemWake helper tests passed ("ends and reconnects a connected desktop whose tunnel no longer answers" and "leaves a connected desktop whose tunnel still answers alone"), as did the web-forwards and editor sleep cases. Observed on this Fedora host: "killingTheShellEndsItsHelperUnitEvenWhenTheHelperIsStopped", "stoppingTheUnitEndsEveryDescendantBeforeItReportsEmpty" and "aResumeFromSleepSendsOneSystemWake" passed. The row's native Ubuntu suspend with an RTC wake alarm never ran (T65, moved to #40), and the w11-sandbox `powercfg /a` record does not exist. I did not observe T81's macOS tests, the WPF resume tests, or the native kill, quit and logoff runs. #40 lists the Ubuntu suspend and the powercfg record under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Linux adapters", "SSO cache writer" and "Attached profile file writer", which cover owner-only writes and refuse a symbolic link or another user's file. The row's first step, seeding synthetic secrets, never ran: the native searches covered only the cached SSO access token, refresh token and client secret. Cross-user access was tried natively only on Windows. #40 now lists both gaps under AC-19: the search for role credentials and the presigned GetCallerIdentity token, and cross-user access on Linux and macOS. That resolves R-45 F-01. The Windows second-user denial and the native permission listings are recorded, but I did not observe them.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: This review host is Linux-only, so I could not run the macOS package suite, `scripts/release.sh` or the native menu flows. The evidence line says several flows were not exercised natively: readiness failure, agent rejection, concurrent editor windows, dirty buffers, replacement, attached profile files, and macOS cancellation and logout. The AWSClient parity tests back the named exceptions, and they passed here: `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble ran 34 tests in 8 suites (Request, Error, Retry and Endpoint parity, SigV4, Transport, Clock skew, Retry quota). #40 lists the unrun flows under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Read the evidence line and the T26, T28, T29, T63, T77, T78 and T80 records at 32acbbb. None of these row steps ran: the Linux upgrade and removal with a connected prior version running, the paused helper-only and plugin-only upgrades, the helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and the recorded artifact hashes. My swift:6.4.2-noble run passed "Installation check" and "Installation check before launch". These back the refusal messages, not the native steps. I did not rebuild or install any package. #40 lists the unrun steps under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Read the evidence line and the T4, T5, T44, T28 and T29 records. On Fedora 43 the final native acceptance has no Viewer launch and no managed browser. On Ubuntu, VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. So the Linux native-integration scenarios are incomplete. I did not observe the recorded feasibility and native runs. #40 lists the gaps under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: Ran `bash scripts/release/test-release-assets.sh`: all 12 fake-gh checks passed and it printed "Every release check passed." The checks confirm three things: the release is created once without the latest mark, a rerun uploads only missing assets, and mark-latest converges on the newest release with a ZIP. Several row steps have no execution: the Homebrew sync and installs, WinGet installs after a rerun, platform jobs finishing at the same time, and the paused older macOS run. I did not observe workflow runs 44963791951 and 44973381483, and I rebuilt no release path. #40 lists the unrun steps under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe", along with the suites "Linux browser preflight" and "Installation check before launch". CapabilityPreflightTests is macOS-only and I did not run it. The native refusals are recorded but I did not observe them: the Windows firewall audit with an STS-first positive control, Linux under strace, and macOS through its app log. Limitation: on Linux the native proof used strace with a plugin-in-place control, not the row's network namespace with a logging proxy and an STS-first control build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Read the evidence line and the T11 and T27 records. These row steps are not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. PersistedStateCompatibilityTests (T11) is macOS-only and I did not run it. #40 lists all of these except the consent, conflict and restore checks (see F-01).

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Observed: the "Helper protocol" suite passed in swift:6.4.2-noble. On this Fedora host helper_host_test passed 13 of 13, and the systemd containment tests passed, including "aSecondInstanceActivatesTheFirst" and "killingTheShellEndsItsHelperUnitEvenWhenTheHelperIsStopped". These were not executed natively: on Linux, the absence of a named pipe or socket, a second launch of the installed shell focusing the first, and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. I did not observe the Windows HelperHostTests. #40 lists the unrun steps under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Ran `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble: 34 tests in 8 suites passed. The Package.resolved files of SSMConnectKit, AWSClient and spikes/helper-feasibility pin only swift-asn1, swift-crypto and yams. aws-sdk-swift, aws-crt-swift and smithy-swift appear only in Tools/FixtureRecorder. Outside that tool and the swift-portability SDKProbe spike, no Swift source imports an SDK, CRT or Smithy module. The row also needs each request except GetSecretValue to succeed natively on every matrix target, and no record shows GetCallerIdentity on Fedora 43 or Ubuntu 24.04. I did not observe the artifact inspections or the native runs on Windows and macOS. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: `node scripts/check-macos-parity.mjs` reported "107 controls, all in the inventory" (exit 0). In a scratch export it failed (exit 1) three ways: with the settings-clipboard-auto-clear entry removed from a copy of the inventory, with `Button("Export Log")` added to a copy of LogView.swift, and with a `Slider` added ("unknown control type Slider"). The swift:6.4.2-noble suite "macOS parity commands" passed. parity_test passed 7 of 7 on Fedora's Qt and on Ubuntu's Qt 6.4 (offscreen), and shell_test's "editorFieldsPickersAndTogglesReachTheSavedProfile" passed on both. Limitations: I did not observe the WPF parity tests (28 of 28) or the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble runs passed five tests: "On Windows and Linux the Viewer gets 120 seconds to read the connection file, and Connect does not wait for them", "Ending the helper removes a connection file still waiting for its window", "A connect removes connection files a killed helper left once their window has passed, and keeps younger ones", "A reconnect keeps the earlier connection file until its own window ends, even after the clock moves forward" and "The missing-Viewer message names this platform's own install". In one of six runs, the older test "The DCV connection file is deleted once the viewer has had time to read it" failed (see F-02). Limitations: I did not observe the macOS launcher and message tests (T51) or the native Ubuntu cold-start Connect (T52). In T52 the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Acceptance Criteria / AC-26 evidence line, AC-11 evidence line, AC-13 evidence line; Test Plan / AC-26, AC-11, AC-13; residual tracker #40 (AC-26, AC-13 and the "ran but were not observed" paragraph naming AC-11)
EVIDENCE: Some evidence lines name Test Plan steps that were never established, but #40 does not list them, so closing #40 as written would not run them. This is the same kind of gap as R-45 F-01; 32acbbb did not cause it. (1) AC-26's row says to "Reinstall the current release and verify it reads each resulting artifact with the same identities, consent, conflict and restore behavior". Its evidence line says "its consent, conflict and restore behavior after the rollback, are not recorded". #40's AC-26 item names only "0.7.1 reading the new build's browser records". (2) AC-11's row asks for "a native UI command/event drive-through proving the macOS app (in-process) and the Windows and Linux shells (through the helper) invoke the same Swift implementation". Its evidence line says "Not established: No single drive-through runs the macOS app and a Windows or Linux shell against the same implementation together". #40 names AC-11 only among checks that "ran but were not observed". (3) AC-13's row runs every platform "from a client with DCV Viewer not installed". The evidence line says the headless flows ran without a Viewer "only on macOS ... and Fedora 43". #40's AC-13 item names the no-DCV target, the zero counts and the concurrent repeat, but not a Viewer-less client on Windows and Ubuntu.
PROPOSAL: Add these to #40: native consent, conflict and restore checks after the 0.7.1 rollback for AC-26; the Viewer-less client on Windows 11 and Ubuntu for AC-13; and, for AC-11, either the combined drive-through or the owner's decision that separate per-platform drive-throughs meet the row. If the owner decides that, reword AC-11's "Not established" clause to match.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Tasks / the helper test behind 5e010aa; SSMConnectKit/Tests/SSMConnectHelperTests/HelperCommandTests.swift, test `connectionFileRemoved` ("The DCV connection file is deleted once the viewer has had time to read it")
EVIDENCE: The first `scripts/linux/test-in-containers.sh noble` run at 32acbbb, made while a Qt shell build ran on the same host, failed: "Expectation failed: FileManager.default.fileExists(atPath: file)" at HelperCommandTests.swift:287 ("failed after 3.688 seconds"; 123 tests, 1 issue). The next unloaded run passed 123 of 123, and four more helper-suite runs under CPU load passed. The test builds its fixture with `dcvCleanupDelay: .milliseconds(200)` (line 282). It checks that the file exists only after `connect` returns, but ShellDCVLauncher starts the 200 ms deletion timer when the Viewer launch is requested (ShellRequests.swift:89-93), before connect returns. When connect takes more than 200 ms to return after the launch, the file is already gone and a correct implementation fails. The swift-portability workflow runs this suite on hosted runners (swift-portability.yml:140-144).
PROPOSAL: Remove the race. Assert that the file exists inside the fake shell's launch handler, or use a cleanup delay long enough to cover connect's return and then wait for removal. Alternatively, drop the existence check, which the 120-second AC-30 test already covers with an injected window.

### R-47

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: Ran at 3da82a3 in /tmp/ssm-impl-review4. `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok" (exit 0). `scripts/linux/test-in-containers.sh noble` passed 123 tests in 15 suites in swift:6.4.2-noble on its first run. `scripts/linux/shell-tests.sh` on this Fedora 43 host passed helper_host_test 13, containment 9, shell_test 15 and parity_test 7. In ssm-connect-shell:noble (Qt 6.4, offscreen) parity_test passed 7 of 7 and shell_test passed 14, with the logind test skipped for want of a session bus. A grep of windows/src, linux/src and linux/qml found no amazonaws.com host and no x-amz header outside tests. Limitations: I did not observe the macOS package suite (381 tests), T27's menu run or the WPF drive-throughs (T20, T61). I judge the per-platform drive-throughs, the boundary check and the graph inspection adequate for this criterion's text. The row's combined macOS and Windows or Linux drive-through never ran, and #40 now lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Read the evidence line and the T27, T28 and T29 records at 3da82a3; nothing in them changed since 32acbbb. Three row steps never ran on any platform: native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43. Single-user mode rests on ConnectionStateMachineTests by owner decision. That suite is macOS-only, so I could not run it on this Linux host. I did not observe the recorded multi-user Connects with a Viewer on macOS, Windows 11 and Ubuntu. #40 lists the unrun steps under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: No run used a target with no DCV server or desktop. No run counted zero password, provisioning and Viewer operations, and no concurrent-capability repeat is recorded. The headless flows ran from a client without a Viewer only on macOS and Fedora 43. In my swift:6.4.2-noble run the "Helper commands" and "macOS parity commands" suites passed; their fake-service web forwards and editor tests cover only part of the row. CapabilityPreflightTests is macOS-only and I did not run it. #40's AC-13 item now also names a Viewer-less client on Windows 11 and Ubuntu 24.04, which resolves R-46 F-01 for this criterion.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "Deleting an attached profile leaves its file untouched" and "An attached profile file is saved only with consent and never over outside changes, which can be applied instead", plus the "Attached profile file writer" suite. No test or native record covers the row's v1 and v2 cross-import, the Save race or unknown-field retention, and Windows has no native conflict run. PersistedStateCompatibilityTests and the ProfileStore tests are macOS-only and I did not run them. #40 lists the unrun steps under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the Client SSO provider tests, among them "A cached token well before expiry is reused without any SSO OIDC call". These row steps never ran natively: pending-action resume, a profile change and Stop during authorization, and a check that healthy established transports keep their target and authorization context. I did not observe the recorded native renewals and sign-ins. #40 lists the unrun steps under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe", "Chrome's version is read from its --version output" and the "macOS parity commands" suite with the Zen refusals. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. I did not observe the recorded Chrome and Zen native runs. #40 lists the unrun steps under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the lease and proxy tests ("An expired lease is refused before any AWS call and asks for recovery", "A lease whose owner is gone is refused before any AWS call", "A proxy of another build, or a lease from before builds were recorded, refuses with the restart message") and "A recovery request for an editor lease that expired during a sleep starts recovery and ends with the editor active". On this Fedora host "userApplicationsRunInTheirOwnTransientScopes" passed. None of these row steps ran natively on any platform: the Windows and Linux killed-helper scenario with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Observed in swift:6.4.2-noble: "systemWake ends and reconnects a connected desktop whose tunnel no longer answers, as macOS does on wake" and "systemWake leaves a connected desktop whose tunnel still answers alone" passed, as did the editor sleep case. Observed on this Fedora host: "killingTheShellEndsItsHelperUnitEvenWhenTheHelperIsStopped", "stoppingTheUnitEndsEveryDescendantBeforeItReportsEmpty" and "aResumeFromSleepSendsOneSystemWake" passed. The row's native Ubuntu suspend with an RTC wake alarm never ran (T65, moved to #40), and the w11-sandbox `powercfg /a` record does not exist. I did not observe T81's macOS tests, the WPF resume tests or the native kill, quit and logoff runs. #40 lists the suspend and the powercfg record under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the Linux adapter, SSO cache writer and attached profile file writer suites, which cover owner-only writes and refuse a symbolic link or another user's file. The row's first step, seeding synthetic secrets, never ran; the native searches looked only for the cached SSO access token, refresh token and client secret. Cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19. I did not observe the Windows second-user denial or the native permission listings.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: This review host is Linux-only, so I could not run the macOS package suite, `scripts/release.sh` or the native menu flows. The evidence line says readiness failure, agent rejection, concurrent editor windows, dirty buffers, replacement, attached profile files, and macOS cancellation and logout were not exercised natively. The AWSClient parity tests behind the named exceptions passed here: `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble ran 34 tests in 8 suites. #40 lists the unrun flows under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Read the evidence line and the T26, T28, T29, T63, T77, T78 and T80 records at 3da82a3. None of these row steps ran: the Linux upgrade and removal with a connected prior version running, the paused helper-only and plugin-only upgrades, the helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and the recorded artifact hashes. My swift:6.4.2-noble run passed the "Installation check before launch" suite, which backs the refusal messages, not the native steps. I did not rebuild or install any package. #40 lists the unrun steps under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Read the evidence line and the T4, T5, T44, T28 and T29 records. On Fedora 43 the final native acceptance has no Viewer launch and no managed browser. On Ubuntu, VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran, so the Linux native-integration scenarios are incomplete. I did not observe the recorded feasibility and native runs. #40 lists the gaps under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: Ran `bash scripts/release/test-release-assets.sh`: every fake-gh check printed ok, ending "Every release check passed." Several row steps have no execution: the Homebrew sync and installs, WinGet installs after a rerun, platform jobs finishing at the same time, and the paused older macOS run. I did not observe workflow runs 44963791951 and 44973381483, and I rebuilt no release path. #40 lists the unrun steps under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe" and the "Installation check before launch" suite. CapabilityPreflightTests is macOS-only and I did not run it. I did not observe the recorded native refusals: the Windows firewall audit with its STS-first positive control, Linux under strace, and macOS through its app log. Limitation: on Linux the native proof used strace with a plugin-in-place control, not the row's network namespace with a logging proxy and an STS-first control build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Read the evidence line and the T11 and T27 records. These row steps are not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. PersistedStateCompatibilityTests (T11) is macOS-only and I did not run it. `gh issue view 40` now lists all four under AC-26, including the consent, conflict and restore checks, which resolves R-46 F-01 for this criterion.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Observed: the "Helper protocol" suite passed in swift:6.4.2-noble. On this Fedora host helper_host_test passed 13 of 13, and the systemd containment tests passed, including "aSecondInstanceActivatesTheFirst" and "killingTheShellEndsItsHelperUnitEvenWhenTheHelperIsStopped". These row steps were not executed natively: on Linux, the absence of a named pipe or socket, a second launch of the installed shell focusing the first, and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. I did not observe the Windows HelperHostTests. #40 lists the unrun steps under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Ran `swift test` on SSMConnectKit/AWSClient in swift:6.4.2-noble: 34 tests in 8 suites passed. The Package.resolved files of SSMConnectKit, AWSClient and spikes/helper-feasibility pin only swift-asn1, swift-crypto and yams. aws-sdk-swift, aws-crt-swift and smithy-swift appear only in Tools/FixtureRecorder's resolved graph. `git grep` for imports of AWS, ClientRuntime, Smithy and AwsCommonRuntimeKit modules found them only in FixtureRecorder and the swift-portability SDKProbe spike. The row also needs each request except GetSecretValue to succeed natively on every matrix target, and no record shows GetCallerIdentity on Fedora 43 or Ubuntu 24.04. I did not observe the artifact inspections or the native runs. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory" (exit 0). In scratch copies under /tmp/ssmr4/parity it failed with exit 1 three ways: settings-clipboard-auto-clear removed from the inventory ("no inventory entry for SettingsView.swift|Stepper|..."), `Button("Export Log")` added to LogView.swift, and a `Slider` added ("unknown control type Slider in LogView.swift"). The swift:6.4.2-noble "macOS parity commands" suite passed. parity_test passed 7 of 7 on Fedora's Qt and on Ubuntu's Qt 6.4 (offscreen), and "editorFieldsPickersAndTogglesReachTheSavedProfile" passed on both. Limitations: I did not observe the WPF parity tests (28 of 28) or the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "On Windows and Linux the Viewer gets 120 seconds to read the connection file, and Connect does not wait for them", "Ending the helper removes a connection file still waiting for its window", "A connect removes connection files a killed helper left once their window has passed, and keeps younger ones", "A reconnect keeps the earlier connection file until its own window ends, even after the clock moves forward" and "The missing-Viewer message names this platform's own install". T82's change (2 s window, removal awaited up to 10 s) resolves R-46 F-02. The rebuilt "The DCV connection file is deleted once the viewer has had time to read it" passed in the full run (2.667 s). It also passed in five helper-suite runs (56 tests each) with the container limited to 0.5 CPU (three runs), 0.2 CPU and 0.1 CPU, taking up to 8.551 s. Limitations: I did not observe the macOS launcher and message tests (T51) or the native Ubuntu cold-start Connect (T52). In T52 the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

### R-48

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design (Migration, performance and release boundaries: "A failed release is retried with Re-run failed jobs ... A manual dispatch on a labelled branch may set `fail_job`"); Test Plan AC-24 row ("Re-run failed jobs after the failed one is fixed publishes its missing assets"); Tasks T85 ("Re-run failed jobs without it publishes the ZIP"); Tasks T84 (README describes Re-run failed jobs)
EVIDENCE: This revision (0e2e2ab) added these steps. GitHub reruns a run with the original event payload, which includes the `workflow_dispatch` inputs, and with the original GITHUB_SHA. The pinned delivery convention says a re-run "repeats the original checkout" (conventions/delivery.md, Workflows and permissions), and knowledge/tag-driven-go-releases.md says "A re-run fixes a transient failure ... It does not fix a deterministic one". The Design states `fail_job` fails the platform job "at its start, on a prerelease only", with no attempt condition. The current fail steps (.github/workflows/release.yml, "Fail on request (test run)", `if: inputs.fail_job == 'macos' && needs.release.outputs.prerelease == 'true'`) would fire again on every attempt. So "Re-run failed jobs without it" cannot happen: the rerun keeps `fail_job=macos` and the macOS job fails again. "After the failed one is fixed" cannot be done by a rerun either, because a rerun cannot pick up a fixed commit. As written, T85's done condition and this AC-24 step cannot be executed against a correct implementation of the Design.
PROPOSAL: Define `fail_job` so it fails only the first attempt (for example `github.run_attempt == 1`), and say so in Design, the AC-24 row and T85. Reword "after the failed one is fixed" so a rerun recovers a transient failure on the same commit, and a code fix releases a new version.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Tasks T85; Test Plan AC-24 row; Design ("A manual dispatch on a labelled branch may set `fail_job`")
EVIDENCE: vhco-pro/version-workflow v0.1.2 (version.yml, read with gh api at ref v0.1.2) tags only when gitversion-tag-action pushes a new tag. On a commit that already carries its tag, GitVersion returns that version, the action skips with `tag-exists`, and `tagged` is false, so no release or platform job runs. T85 orders the steps as: the labelled run tags the head, then "a dispatch with `fail_job=macos`". On the same head that dispatch tags nothing and publishes nothing. Every new push to the labelled branch starts its own push run without `fail_job`, which tags that head first. The step works only through an unstated sequence, such as a `[skip ci]` push followed by the dispatch, or cancelling the push run before its version job. This was added in 0e2e2ab.
PROPOSAL: In T85 and the AC-24 row, state how the `fail_job` dispatch reaches an untagged head, for example a `[skip ci]` commit on the labelled branch followed by the dispatch. Record the commit and tag in the evidence.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan AC-24 row ("a run whose checks fail pushes no tag"); Tasks T83, T85
EVIDENCE: The AC-24 row added in 0e2e2ab requires that a run whose checks fail pushes no tag, but no task executes it. T85 lists the unlabelled run, the labelled run, the `fail_job` dispatch and the rerun, and T83's done condition checks actionlint, test-release-assets.sh and the absence of direct GitVersion calls. The row also names no branch. A failing run on an unlabelled branch pushes no tag whether or not `version` depends on the checks (version.yml gate: `github.ref_name == default_branch || labelled`). So the step can pass on a workflow whose version job runs without `needs:` on the checks.
PROPOSAL: Make the step observable on a branch that would tag: either a labelled run with a deliberately failing check pushes no tag, or a static check that `version` `needs:` every check job and that every publishing job `needs: version` and gates on `tagged`. Add it to T83 or T85.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Acceptance Criteria AC-24; Test Plan AC-24 row; Design release paragraph
EVIDENCE: The owner's question was why the release stopped using the shared tag action. The revision's answer (versioning through vhco-pro/version-workflow with the bundled configuration, after the checks, with only that run's tag published) exists only in Design and in the AC-24 proof row. The AC-24 text is unchanged: "macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages." A release that calls GitVersion directly with a repository `gitversion.yml`, which is the defect that started this revision, satisfies that text. The standard says a criterion states the end state, and IDs are never reused.
PROPOSAL: Add a new criterion (AC-31) for the versioning end state: each release version is calculated and tagged once, after the checks pass, by vhco-pro/version-workflow with the action's bundled GitVersion configuration, only on main or a labelled PR head, and only the tag that run pushed is published. Move the version-workflow checks from the AC-24 row into an AC-31 row.

FINDING: F-05
KIND: judgement
SEVERITY: should-fix
WHERE: Design release paragraph; Tasks T83
EVIDENCE: The Design defines the `release-latest` group but not the concurrency of `ci.yml` itself. The shared example it follows (go-release-workflow examples/same-workflow/ci.yml) sets `concurrency: group: ci-${{ github.ref }}`, `cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}`. In this repository the publishing jobs run in the same run, for up to 90 minutes on Windows and 120 on Linux. On a labelled branch, a new push would then cancel a run that has already pushed its prerelease tag partway through publication. The next run tags a new version and leaves the earlier prerelease partly published. On main, cancelling in progress would do the same to a stable release. The Design leaves the choice open, and the delivery convention asks to "Serialize publication where competing runs could conflict".
PROPOSAL: State the `ci.yml` concurrency in Design and T83: on main, queue and never cancel. On branches, either never cancel a run once its version job has tagged, or accept a partial prerelease and recover it with Re-run failed jobs, and say which.

FINDING: F-06
KIND: judgement
SEVERITY: should-fix
WHERE: Design ("Its checks (the portability, AWS client and helper jobs and the release script tests) run first"); Tasks T83; Open Questions
EVIDENCE: The checks before the tag leave out the WPF shell tests (`dotnet test windows/SSMConnect.slnx`, release.yml windows job), the Qt shell, host and parity tests (packaging/linux/build-packages.sh:95-104), the macOS app build (`scripts/release.sh`) and the full macOS package suite. The helper job on macOS filters to the helper, workflow and AWS tests (swift-portability.yml:140-144). Those run only inside the platform jobs, after the tag, and only on runs that tag. So a deterministic shell test failure on main gets a stable tag and a release missing that platform's asset. knowledge/tag-driven-go-releases.md explains that checks before the tag "protect the version number from tags that never get an artifact" and that a version needs "All caller checks to pass". Untagged branch pushes never run the shell tests at all. Choosing which checks gate the tag is a trade-off the document settles without an Open Question ("Open Questions: None."). This was added in 0e2e2ab.
PROPOSAL: Raise an Open Question: run the shell, Qt and macOS app tests as check jobs before `version` (longer CI on every push, a tag only for a commit whose platform tests pass), or keep them in the platform jobs (faster, and a tag can lack an asset).

FINDING: F-07
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter `covers`; Tasks T83, T84
EVIDENCE: T83 deletes the root `gitversion.yml` and T84 edits `README.md`. Neither path is in `covers` (frontmatter lists SSMConnectKit/, SSMConnect/, windows/, linux/, contracts/, packaging/, project.yml, scripts/, .github/workflows/, spikes/...). The standard says covers lists every path whose change can affect the feature. `feature_tree_clean` reads it, so an uncommitted `gitversion.yml` deletion or README change would not hold the gate. R-22 raised the same kind of omission for spikes/helper-feasibility/. This revision added the gitversion.yml dependency.
PROPOSAL: Add `gitversion.yml` (while it exists) and `README.md` to `covers`.

FINDING: F-08
KIND: judgement
SEVERITY: nit
WHERE: Context, Owner summary (lines 95-105 and 125-130); Tasks T86
EVIDENCE: The summary still says "No acceptance criterion is ticked: by owner decision of 2026-11-24, each carries its evidence and a residual on #40", but 0e2e2ab removed every evidence and residual line, and they return only in T86. The added revision paragraph leaves out material changes in Design. `chore` commits, including dependency updates, now bump the patch and so cut a full release, where `gitversion.yml` marked them no-bump. The `release:preview` label replaces `test_tag`. Checks now run on every branch push. Recovery is Re-run failed jobs. A tag pushed by hand is no longer released. T86 re-adds `Residual: #40` lines, but the standard says a residual needs the owner's decision and a revision resets residuals.
PROPOSAL: Say the evidence and residuals return in T86 after the owner reconfirms the residuals, and list the release behavior changes above in the summary's revision paragraph.

FINDING: F-09
KIND: factual
SEVERITY: nit
WHERE: Sources; Design release paragraph
EVIDENCE: The revision relies on vhco-pro/version-workflow v0.1.2 (`.github/workflows/version.yml`), the go-release-workflow `examples/same-workflow/ci.yml` and `preview.yml`, conventions/delivery.md, knowledge/shared-delivery.md and knowledge/tag-driven-go-releases.md, and on the owner's 2026-11-24 question. Sources lists none of them. Its only vhco-pro/docs entries are feature-documents.md and humanize-prose.md.
PROPOSAL: Add each page with its pinned ref and the claim it supports, and the owner's 2026-11-24 request.

FINDING: F-10
KIND: factual
SEVERITY: nit
WHERE: Tasks T84; Design release paragraph
EVIDENCE: Once T83 removes release.yml and gitversion.yml, other committed text goes stale and no task updates it. docs/specs/macos-trusted-distribution.spec.md:167 links `../../.github/workflows/release.yml`. docs/specs/ssm-connect.spec.md:525-530, the client spec Context names as defining current behavior, describes `gitversion.yml` with chore commits causing "no bump, no release". The codeql.yml header says it "Mirrors the release workflow's" build environment.
PROPOSAL: Extend T84, or add a task, to update those references to ci.yml and the bundled-configuration behavior.

FINDING: F-11
KIND: factual
SEVERITY: nit
WHERE: Tasks T85
EVIDENCE: `gh label list -R vhco-pro/ssm-connect` shows no `release:preview` label, and PR #41 (head feat/shared-swift-core, open) has no labels. `gh pr edit --add-label release:preview` fails for a label the repository does not have. T85 and T83 do not create it.
PROPOSAL: Have T85 create the `release:preview` label before labelling PR #41.

### R-49

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Acceptance Criteria AC-31 ("tagged once, after every check of its run has passed"); Test Plan AC-31 row ("the version job needs every check job"); Design, Migration, performance and release boundaries ("Its checks (the AWS client and helper tests on Linux, Windows and macOS, and the release script tests) run first" and "The shell, Qt and macOS app tests run inside the platform jobs after the tag, as the release's own checks"); Context, Owner summary ("The shell, Qt and macOS app tests still run after the tag"); Tasks T83 ("needing every check job")
EVIDENCE: Following the owner's answer to R-48 F-06, the Design calls the shell, Qt and macOS app tests checks of the same run that run after the tag. The new AC-31 says the version is tagged "after every check of its run has passed". Read literally, a correct implementation of the Design fails AC-31, because some checks of the run run after the tag. A reviewer could rule it either way. "Check job" is not defined in AC-31, its row or T83, so the committed graph check can either hard-code the four named check jobs or treat every job outside the version and publishing set as a check. With a hard-coded list, a check job added later without `needs` on the version job passes the check.
PROPOSAL: Reword AC-31 to say the tag follows every check job of its run, naming those jobs as the ones that run before the version job and are not release, platform or latest-mark jobs. Have the graph check in the AC-31 row and T83 count every job outside that publishing set as a check job.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Tasks T83 ("`swift-portability.yml`'s AWS client and helper jobs moved into it without its spike job"); Design, Integration and feasibility ("ran through the former `swift-portability.yml` workflow and its runner, which stay as history and are not a CI check"); Design, Migration, performance and release boundaries ("no feasibility spike runs in CI"); Context, Owner summary ("without the feasibility spikes")
EVIDENCE: The owner decided that no feasibility spike runs in the workflows. At this commit `.github/workflows/swift-portability.yml` has a `portability` job that runs `bash spikes/swift-portability/run.sh` (line 67), triggered on push to feat/shared-swift-core with path filters (lines 3 to 28) and on workflow_dispatch. T83 says release.yml is "folded into" ci.yml but only that swift-portability.yml's other two jobs are "moved into it without its spike job". One literal reading leaves the spike job and its push trigger in swift-portability.yml. "Stay as history" could mean the file stays in the tree or only in Git history. No done condition of T83 and no row in the Test Plan checks that no workflow runs a spike, so an implementation that keeps the spike workflow passes every listed check.
PROPOSAL: State in T83 and the Integration paragraph that swift-portability.yml is deleted and the runner stays only as a file. Add to T83's done condition that no workflow under .github/workflows references `spikes/`.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Test Plan AC-31 row ("every release, platform and latest-mark job needs the version job and runs only on its `tagged` output"); Tasks T83 ("then the release, platform and latest-mark jobs needing it"); Design ("every publishing job needs the version job and acts only on its `tagged` output")
EVIDENCE: The Design requires every publishing job to need the version job. The workflow being folded in has a separate `winget` job that submits the WinGet manifest (.github/workflows/release.yml:321-350, `needs: [release, windows]`, environment `winget`). The AC-31 row and T83 list only the release, platform and latest-mark jobs. So a graph check written to the row may skip the WinGet submission job, which the Design counts as a publishing job.
PROPOSAL: Name the WinGet submission job in the AC-31 row and T83, or say "every publishing job (release, platform, latest-mark and WinGet submission)".

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Design, Integration and feasibility ("the AWS client and helper jobs of ci.yml test the code it probed")
EVIDENCE: This revision (cd15a7d) added this sentence. The spike compiled and ran the region validator and AWS config parser. Their unit tests, `SSMConnectKit/Tests/SSMConnectKitTests/Models/AWSRegionTests.swift` and `Services/AWSConfigParserTests.swift`, belong to SSMConnectKitTests, which is declared only under `#if os(macOS)` (SSMConnectKit/Package.swift:110-158). The helper job's filters (`SSMConnectHelperTests|SSMConnectWorkflowTests|SSMConnectAWSTests` plus the platform test target, swift-portability.yml:134-144) exclude it on every OS. The AWS client and helper jobs build that code on Linux and Windows and exercise it only through the helper tests. They do not run its tests there.
PROPOSAL: Narrow the sentence to say the jobs build the code the spike probed and run the helper protocol tests, and that the region and config parser tests run on macOS only.

FINDING: F-05
KIND: factual
SEVERITY: nit
WHERE: Design, Migration, performance and release boundaries ("on a branch a new push cancels the older run, so a prerelease cancelled partway stays partly published until Re-run failed jobs completes it, or is left" and "A job that failed for a transient reason is retried with Re-run failed jobs"); Context, Owner summary ("a failed release is retried with Re-run failed jobs"); Tasks T84 (README describes Re-run failed jobs); Sources (Delivery conventions and shared delivery entry, "the same-workflow arrangement without an App with its rerun recovery")
EVIDENCE: This revision (cd15a7d, applying R-48 F-05) added the concurrency sentence. A re-run attempt is queued again under the same `ci-${{ github.ref }}` group. GitHub cancels a pending run in the group when a new one queues, and with `cancel-in-progress` true it also cancels the running one. So re-running an older branch run cancels a newer run that is publishing its own prerelease. Re-running an older main run while a newer one is pending cancels the pending run, and the newest main commits stay unreleased until another push or a dispatch. The Design does not define either path. The pinned conventions/delivery.md (Workflows and permissions) says "Recover a failed release run with a fresh dispatch on the current head, not a re-run". The rerun recovery comes only from knowledge/tag-driven-go-releases.md ("Same workflow or separate workflows") and the shared example, but Sources attributes it to delivery.md and shared-delivery.md, and neither page states it.
PROPOSAL: Say to re-run only when no other run of that ref is queued or running, and otherwise to dispatch on the current head. Note that the delivery convention's fresh-dispatch rule does not apply because a fresh dispatch on a head that already has its tag releases nothing. Cite tag-driven-go-releases.md for the rerun recovery.

### R-50

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Design, Migration, performance and release boundaries (line 898, "The shell, Qt and macOS app tests run inside the platform jobs after the tag, as the release's own checks"); Design, Integration and feasibility (line 585, "the region and config parser tests run on macOS only"); Context, Owner summary (lines 112 to 114, "The shell, Qt and macOS app tests still run after the tag, so a platform test that always fails leaves that release without its asset"); Tasks T83 (no step adds them)
EVIDENCE: The macOS platform job that T83 folds into ci.yml runs no test at all. `.github/workflows/release.yml:129-196` checks out, installs XcodeGen, stamps the version and runs `./scripts/release.sh`, which does only `xcodebuild build`, a helper presence check and `codesign --verify` (scripts/release.sh:33-52). project.yml:86-87 says there is no Xcode test target. The baseline release.yml at eb4f0bc also ran no tests. The macOS package suite, SSMConnectKitTests, which holds the region and config parser tests, runs only in `.github/workflows/codeql.yml:77-79`, triggered on pull_request to main, a weekly schedule and dispatch. The macOS helper job filters to `SSMConnectHelperTests|SSMConnectWorkflowTests|SSMConnectAWSTests` (swift-portability.yml:142). So under T83 the macOS app tests run in no job of ci.yml, before or after the tag. The Windows job does run `dotnet test` (release.yml:260) and the Linux job runs the Qt host, shell and parity tests (packaging/linux/build-packages.sh:96-105), so the claim holds for those two only. One implementer folds release.yml as it is and the macOS asset ships with no test. Another adds `swift test --package-path SSMConnectKit` to the macOS job to match the Design. The owner reads in the summary that macOS tests guard the macOS asset, which is not so. The line 898 sentence came from cd15a7d, applying R-48 F-06, whose evidence wrongly listed "the full macOS package suite" among the tests inside the platform jobs. The line 585 sentence came from 4ffc162, applying R-49 F-04.
PROPOSAL: Either have T83 run the full macOS package suite inside the macOS platform job (or in the macOS check job before the version job), or correct the Design, the Integration sentence and the Owner summary to say the macOS job builds and verifies the signed app with no tests, and the macOS package suite runs only in CodeQL on PRs to main and weekly. If tests are added after the tag, keep them inside the macOS platform job so AC-31's set of check jobs stays as written.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-31 ("every job other than the version job and the release, platform, latest-mark and WinGet submission jobs that publish"); Test Plan AC-31 row ("counts every job that does not depend on the version job as a check job"); Tasks T83 ("each job that does not depend on it")
EVIDENCE: 4ffc162 added these two definitions of a check job, applying R-49 F-01. They agree only while every job that depends on the version job is a publishing job. A job added after the version job that does not publish, such as a separate post-tag test job, is a check job by AC-31, which then cannot be met, but not by the row's graph check, which passes. No such job is planned today.
PROPOSAL: Use one definition in all three places, for example AC-31's set of publishing jobs, and have the graph check also fail when a job depending on the version job is not one of them.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Design, Migration, performance and release boundaries (line 914 to 917, "The macOS job sets it after uploading its ZIP ... that check and the update run as one step in a repository-wide `release-latest` concurrency group"; line 938 to 940, "The Windows job builds a per-user WiX MSI ..., uploads it, and then submits a WinGet manifest"); Acceptance Criteria AC-31 and its Test Plan row ("latest-mark and WinGet submission jobs"); Tasks T83
EVIDENCE: GitHub Actions accepts `concurrency` only at workflow or job level, not on a step. The workflow being folded in already has separate `macos-latest` (release.yml:198-224, job-level `concurrency: group: release-latest`) and `winget` (release.yml:321-350) jobs, which AC-31, its row and T83 now name as jobs. The Design still describes both as steps of the macOS and Windows jobs. The step wording predates this revision (0ffb4ce and 3040421); AC-31's job names come from cd15a7d and 4ffc162.
PROPOSAL: Say in the Design that a separate latest-mark job, needing the macOS job, runs in the queued `release-latest` group, and that a separate WinGet submission job, needing the Windows job, submits the manifest for stable releases only.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Design, Migration, performance and release boundaries (line 926 to 929, "otherwise the newer run releases the current head and the older release keeps its missing asset")
EVIDENCE: 4ffc162 added this sentence, applying R-49 F-05. The bundled configuration of gitversion-tag-action at the pin version-workflow v0.1.2 uses (8cf5869, gitversion.yml) sets main to `increment: None` with commit-message incrementing, so a newer main run whose commits since the tag are only `docs`, `style`, `test` or `ci` computes the existing version, finds its tag and releases nothing. The sentence also reads as if the older release's asset is lost for good. But the same paragraph allows Re-run failed jobs once no other run of the ref is queued or running, so the older release can still be completed after the newer run ends.
PROPOSAL: Reword to say that while another run of the ref is queued or running, the older run waits, and is re-run with Re-run failed jobs once that run has finished.

### R-51

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Design, Migration, performance and release boundaries ("The macOS job builds and verifies the signed app and runs no tests; the macOS package suite runs in CodeQL on PRs to main and weekly"); Design, Integration and feasibility ("the region and config parser tests run only in the macOS package suite, which CodeQL runs on PRs to main and weekly"); Context, Owner summary ("the macOS job builds and verifies the signed app without running tests, and the macOS package suite runs in CodeQL on PRs to main and weekly"); Tasks T83; Open Questions ("None.")
EVIDENCE: ef4840b applied R-50 F-01 by correcting the text rather than adding the suite, so the document now settles that the macOS ZIP, which Homebrew installs, is tagged and published with no run of the macOS package suite (SSMConnectKitTests) before or after the tag. At this commit the macOS job runs only `./scripts/release.sh` (.github/workflows/release.yml:129-196), which does `xcodebuild build` and `codesign --verify` (scripts/release.sh:33, 52). The macOS check job filters to `SSMConnectHelperTests|SSMConnectWorkflowTests|SSMConnectAWSTests` (swift-portability.yml:142). The full suite runs only in codeql.yml:77-79, triggered on pull_request to main, weekly and dispatch (codeql.yml:12-17). `gh api repos/vhco-pro/ssm-connect/branches/main` returns `"protected":false` with no required checks, so CodeQL's suite gates no merge and no direct push to main. The pinned delivery convention says "Test before publication" (conventions/delivery.md, Workflows and permissions). knowledge/tag-driven-go-releases.md says a version needs "All caller checks to pass". The owner decided to keep the platform tests after the tag on R-48 F-06's evidence, which wrongly listed the macOS suite among the tests inside the platform jobs (R-50 F-01). So the owner never chose to publish macOS with no test in the run. Fixing this is cheap: the macOS leg of the existing helper check job can drop its filter and run `swift test --package-path SSMConnectKit` before the version job, and it stays a check job under AC-31. The standard says every trade-off the document settles is an open question.
PROPOSAL: Raise an Open Question. Option A: run the full macOS package suite in the macOS check job before the version job (T83, Design, Owner summary). Option B: keep the macOS ZIP published with no test in its run until #43. Fold the owner's answer into Design, T83 and the summary.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Test Plan AC-24 row ("Pausing an older run's macOS job just before its latest step, completing a newer release's publication, and then resuming the older run leaves the newer release latest")
EVIDENCE: Applying R-50 F-03, ef4840b made the latest mark a separate latest-mark job that needs the macOS job (Design: "A separate latest-mark job, needing the macOS job, sets it once the ZIP is uploaded"). AC-31 also lists it as its own publishing job. The AC-24 row still describes a latest step inside the macOS job, which the Design no longer has. R-50 F-03's WHERE did not name this row, so it was left out of the fix.
PROPOSAL: Reword the step: "Holding an older run's latest-mark job before it starts, completing a newer release's publication, and then letting the older latest-mark job run leaves the newer release latest".

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Design, Integration and feasibility ("the AWS client and helper jobs of ci.yml build the code it probed on every platform and run the helper protocol tests, the region and config parser tests run only in the macOS package suite, which CodeQL runs on PRs to main and weekly, and its SDK half builds dependencies the app no longer uses (AC-28)")
EVIDENCE: ef4840b put the CodeQL clause into this sentence. The sentence now joins three independent clauses with commas. "its SDK half" refers back to the spike, but it now directly follows "the macOS package suite, which CodeQL runs", so it reads as the suite's or CodeQL's SDK half.
PROPOSAL: Split the sentence: "... and run the helper protocol tests. The region and config parser tests run only in the macOS package suite, which CodeQL runs on PRs to main and weekly. The spike's SDK half builds dependencies the app no longer uses (AC-28)."

### R-52

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Frontmatter `covers`; Tasks T83 (file list "`scripts/release/`, `spikes/`" and done condition "`spikes/` no longer exists"); Design, First increment ("Both are deleted, with the `spikes/` folders")
EVIDENCE: 350c27e removed `spikes/swift-portability/` and `spikes/helper-feasibility/` from `covers`. But at this commit both folders are still in the tree (`ls spikes` lists helper-feasibility and swift-portability), and deleting them is an unfinished part of T83, which names `spikes/` among its files and requires it gone. The standard says `covers` lists every path whose change can affect the feature, and `feature_tree_clean` reads it. R-48 F-07 added `gitversion.yml` "while it exists" for this reason, and that entry stays. I checked this in a scratch clone at 350c27e on a branch named feat/shared-swift-core. With `spikes/` deleted and not committed, `vh-adlc gate complete` did not list `feature_tree_clean` among its failing conditions. After `gitversion.yml` was also deleted, it did. So the uncommitted T83 deletion would not hold the gate, and the document handles two paths T83 removes in two different ways.
PROPOSAL: Put `spikes/` back in `covers` until T83 has deleted it, the same way `gitversion.yml` is kept.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Tasks T83 (done condition); Test Plan AC-31 row; the rule is also stated in Context, Owner summary ("the full macOS package suite runs before the tag, so a failing macOS test blocks it"), Design, First increment ("The region and config parser tests run in the full macOS package suite, which the macOS check job runs before the tag"), Design, Migration, performance and release boundaries ("the full macOS package suite on macOS" and "The full macOS package suite runs in the macOS check job before the tag, so a failing macOS test blocks the tag"), T83 ("the macOS helper leg running the full macOS package suite") and Sources (owner decisions, review R-51)
EVIDENCE: 350c27e folds in the owner's answer to R-51 F-01: the full macOS package suite runs in the macOS check job before the tag. No check enforces it. T83's done condition lists actionlint, `scripts/release/test-release-assets.sh` with its graph check, no direct GitVersion call, no workflow referencing `spikes/`, and `spikes/` being gone. The AC-31 row checks the version-workflow call, the `needs` graph and the label behavior. AC-20's row is a native run, not the CI job. The macOS leg runs today with a filter (`swift test --package-path SSMConnectKit --filter 'SSMConnectHelperTests|SSMConnectWorkflowTests|SSMConnectAWSTests'`, .github/workflows/swift-portability.yml:142). An implementation that moves that job into ci.yml unchanged passes every listed check, and the macOS ZIP still ships without the suite running in its run. R-49 F-02 found the same gap for the spike job, and the fix there was the "no workflow references `spikes/`" done condition.
PROPOSAL: Add to T83's done condition, and to the committed check in the AC-31 row, that the macOS check job runs `swift test --package-path SSMConnectKit` with no `--filter`. Have the check fail on a copy of `ci.yml` that restores the filter.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Design, First increment ("stdin redirected from a request file and stdout/stderr redirected to files (`spikes/swift-portability/run.sh:29-31` at `b1c433f`)")
EVIDENCE: 350c27e pinned this citation to `b1c433f`. In `git show b1c433f:spikes/swift-portability/run.sh`, line 29 is the `swiftc` output and build-log redirect, line 30 starts the probe, line 31 redirects stdin from `requests.jsonl`, and line 32 redirects stdout and stderr to `core-responses.jsonl` and `core-runtime.log`. The cited range leaves out the stdout and stderr redirect. The range has been off since b48b9b5 (`git diff b1c433f HEAD -- spikes/` is empty), but this revision fixed it to a commit.
PROPOSAL: Cite `spikes/swift-portability/run.sh:30-32` at `b1c433f`.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Design, First increment ("The spike's SDK half built dependencies the app no longer uses (AC-28). It used native `ubuntu-24.04` and `windows-2025` hosted runners ... It compiled the existing region validator and AWS config parser unchanged")
EVIDENCE: This revision split the sentence as R-51 F-03 proposed. The two "It" sentences now follow "The spike's SDK half", so they read as being about the SDK half. But compiling the region validator and config parser and running the helper probe was the other half of the spike (run.sh:24-32 at b1c433f). The SDK probe comes later (run.sh:53).
PROPOSAL: Start the next sentence with "The spike used native ..." so both "It" sentences refer to the whole spike.

### R-53

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Tasks T83, T85 (no task makes the full macOS package suite pass on a hosted runner); Design, Migration, performance and release boundaries ("The full macOS package suite runs in the macOS check job before the tag, so a failing macOS test blocks the tag"); Design, First increment ("which the macOS check job runs before the tag"); Context, Owner summary ("the full macOS package suite runs before the tag, so a failing macOS test blocks it"); Test Plan AC-24 and AC-31 rows ("with the label one run tags a prerelease after its checks")
EVIDENCE: The full macOS package suite already fails on a hosted runner at this code. CodeQL run 45459504042 (pull_request on PR #41, head b1c433f, attempt 1, macos-26) failed in its "Run Swift unit tests" step (`swift test --package-path SSMConnectKit`), the same command the revision now makes a tag gate. The log shows: `Test "Turning web forwards off while they start ends the ssh that start opens" recorded an issue at WebForwardsStateMachineTests.swift:477:26: Expectation failed: (tunnel.handles → []).first → nil` and `Test run with 385 tests in 48 suites failed ... with 1 issue`. `git diff --stat b1c433f 4fcef8b` changes only this document, so HEAD runs the same code. The test (`stopWhileStartingEndsSSH`, added by T81) sleeps a fixed 100 ms after `connect()` and then expects the tunnel to have been started. On a slower runner the stop arrives before the start, so no handle exists. T81 was proven only on the owner's Mac. Under 350c27e and 4fcef8b this suite gates the version job, so T85's labelled run does not tag until the test passes on the hosted macOS runner, and no task fixes it or names it. The earlier swift-portability helper leg passed on macos-15 only because its `--filter` left SSMConnectKitTests out.
PROPOSAL: Add a task before T85, failing first, that removes the timing assumption in `stopWhileStartingEndsSSH` (for example by waiting until the fake tunnel records its start before calling `stop()`). Its done condition is that the unfiltered macOS package suite passes in the macOS check job on the hosted runner.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan AC-24 row ("Holding an older run's latest-mark job before it starts, completing a newer release's publication, and then letting the older latest-mark job run leaves the newer release latest, and Homebrew installs its ZIP"); Design, Migration, performance and release boundaries ("so a paused older run decides only after a newer one has finished"; "`ci.yml` runs one at a time per ref ... on `main` a new run queues and never cancels one in progress"; "A rerun joins the ref's concurrency group again")
EVIDENCE: Only `main` gets stable releases (version.yml at 46a1ac93, gate step: `github.ref_name == github.event.repository.default_branch || labelled`), and only a stable release can be marked latest (release.yml:203-206: mark-latest "never considers a prerelease"). cd15a7d gave `ci.yml` the shared example's workflow-level group `ci-${{ github.ref }}`. Under that group, while an older main run is in progress, including while its latest-mark job is held, a newer main run stays pending and cannot publish. The Design says the same about reruns. So the step cannot be staged as written with two stable releases. The only reachable late-older case is a Re-run failed jobs attempt after the newer run has finished, which the row's earlier step already covers ("a macOS ZIP uploaded to an older release after a newer one already has its ZIP leaves the newer release latest"). One implementer stages the step with an older prerelease run, which passes trivially because mark-latest ignores prereleases. Another uses the fake-gh mark-latest check. A third records it as unexecutable. 350c27e reworded the step (R-51 F-02) but kept its premise. The old AC-24 evidence at 3da82a3 already listed "the paused older macOS run" as not recorded.
PROPOSAL: Remove the holding step from the AC-24 row, or restate it as the committed fake-gh check that mark-latest run after a newer release has its ZIP leaves that newer release latest. In the Design, say that per-ref serialization on main leaves a Re-run failed jobs attempt as the only late older run, and that the `release-latest` group and mark-latest's newest-with-ZIP rule cover it.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Test Plan AC-31 row ("the macOS check job runs `swift test --package-path SSMConnectKit` with no `--filter`" and "with the macOS filter restored"); Tasks T83 ("the macOS helper leg running the full macOS package suite" and done condition "a `--filter` on the macOS check job's `swift test --package-path SSMConnectKit`"); Design, First increment ("which the macOS check job runs before the tag")
EVIDENCE: The job T83 moves into `ci.yml` is one matrix job, `helper`, with legs on ubuntu-24.04, windows-2025 and macos-15. A single bash step picks the command by `$RUNNER_OS` (.github/workflows/swift-portability.yml:111-145). T83 calls the macOS part a "leg", while the AC-31 row and T83's done condition call it "the macOS check job". If the matrix is kept, the graph check has to read the macOS branch of a shell conditional to find "the macOS check job". A check that only looks for an unfiltered `swift test --package-path SSMConnectKit` line anywhere would also pass if that line ended up in the Linux or Windows branch. R-52 F-02's proposal brought the phrase in.
PROPOSAL: Have T83 give the macOS package suite its own check job with a macOS `runs-on`, and have the graph check read that job by name.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Sources ("Delivery conventions and shared delivery: ... `version-workflow` tagging after checks, and the same-workflow arrangement without an App"); Design, Migration, performance and release boundaries ("Versioning and publication follow the delivery standard (`conventions/delivery.md` and `knowledge/shared-delivery.md` at the pinned docs revision), in the same-workflow arrangement for a repository without a release GitHub App")
EVIDENCE: At 0c983f6, conventions/delivery.md never mentions a same-workflow arrangement or a repository without an App. knowledge/shared-delivery.md only says go-release-workflow has "one example folder per arrangement". The arrangement and its `GITHUB_TOKEN` tag push are defined in knowledge/tag-driven-go-releases.md, "Same workflow or separate workflows" (table rows "How the release starts" and "Tag push identity"). Sources cites that page only for checks before the tag and the rerun. R-49 F-05 moved the rerun attribution to tag-driven-go-releases.md but left the arrangement under the other two pages.
PROPOSAL: Credit the same-workflow arrangement without an App to knowledge/tag-driven-go-releases.md, in both the Sources entry and the Design citation.

All four R-52 findings are resolved at 4fcef8b. F-01: `spikes/` is back in `covers`. F-02: the AC-31 row and T83's done condition require an unfiltered macOS suite and fail when the filter is restored. F-03: the citation now reads `run.sh:30-32` at `b1c433f`, and git show confirms lines 30 to 32. F-04: the sentence now reads "The spike used native ...". `vh-adlc lint` passes. `vh-adlc gate planned` fails only on spec_review_fresh, accepted and on_feature_branch_if_set, which is expected for a revised draft reviewed in a detached worktree.

### R-54

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: Tasks T87 (change "waits until the fake tunnel has recorded its start before calling `stop()`" and done condition "with the fake tunnel's start delayed past 100 ms the old wait fails and the new one passes"); the property it must keep is stated in the Test Plan AC-18 row ("Turn Off Web Forwards while they start ends the ssh") and in T81's evidence ("Turn Off Web Forwards while the ssh start is in flight ends the handle that start returns")
EVIDENCE: bfd7b03 added T87 from R-53 F-01's proposal. In the test, the fake's start is already delayed 300 ms (`tunnel.startDelay = .milliseconds(300)`, WebForwardsStateMachineTests.swift:469), the test sleeps 100 ms (:473), and this passed on MacBook-Pro under T81. So "start delayed past 100 ms" is the current setup, and under it the old wait passes. It does not fail. FakeSSHTunnel.start (WebForwardsStateMachineTests.swift:57-65) records its start (`recorder.append("ssh")`, `handles.append`) only after `try? await Task.sleep(for: startDelay)`, which means after the delay. The machine runs `try Task.checkCancellation()` just before `tunnel.start` (SSMConnectWorkflow/WebForwardsStateMachine.swift:337-338), and `stop()` cancels the task (:153-155). If start had been entered, cancellation would end the fake's swallowed sleep and a handle would still be recorded. So the empty `tunnel.handles` in CodeQL run 45459504042 (`gh run view 45459504042 --log-failed`: "WebForwardsStateMachineTests.swift:477:26: Expectation failed: (tunnel.handles → []).first → nil") means stop came before start was entered: the steps before the tunnel start took over 100 ms on the hosted runner. This leads to two problems. First, an implementer who waits on what the fake records today (`handles` or "ssh") calls `stop()` only after start has returned. The test still passes, but it no longer stops web forwards while they start, which is the AC-18 property T81 added it for. A second implementer adds an entry signal to the fake. Second, the failing-first step as written cannot show the old wait failing. To reproduce the hosted failure, a step before the tunnel start has to be delayed, for example the key generator or the SSH session.
PROPOSAL: Reword T87: the fake tunnel records when its start is entered, before its delay, and the test waits for that before calling `stop()`. The done condition becomes: with a step before the tunnel start (for example the key generator) delayed past 100 ms, the old wait fails with no handle and the new one passes, and the unfiltered suite passes in the `macos-package` job on the hosted runner.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Test Plan AC-31 row ("the `macos-package` check job runs on a macOS runner and runs `swift test --package-path SSMConnectKit` with no `--filter`; it fails on copies of `ci.yml` with one of those `needs` or the gate removed, with a non-publishing job added after the version job, and with the macOS filter restored"); Tasks T83 (done condition lists "a `--filter` on the `macos-package` job's `swift test --package-path SSMConnectKit`" and never mentions the runner); Design, Migration, performance and release boundaries ("runs in the `macos-package` check job, on a macOS runner, before the tag")
EVIDENCE: bfd7b03 added "runs on a macOS runner" to the AC-31 row's check. It did not add a copy of `ci.yml` that the check must reject for it, and it added nothing about the runner to T83's done condition. In SSMConnectKit/Package.swift, SSMConnectKitTests and the macOS targets are declared only under `#if os(macOS)` (Package.swift:111-160). On Linux, `swift test --package-path SSMConnectKit` builds and passes without them; T82's evidence runs the full suite in the Fedora 43 image. If `macos-package` is given an ubuntu `runs-on`, its step stays green while running none of the macOS package suite, including the WebForwards test T87 fixes. A graph check written to T83's done condition, or one that passes every listed must-fail copy, can still skip the runner check. That leaves the guarantee the owner chose in R-51 (a failing macOS test blocks the tag) without a proof.
PROPOSAL: Add to the AC-31 row's must-fail list, and to T83's done condition, a copy of `ci.yml` whose `macos-package` job has a non-macOS `runs-on`, which the graph check must reject.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Context, Owner summary ("in one workflow that also publishes (AC-31, T83 to T86)"); Tasks T86 ("updating AC-24's and adding AC-31's from T83 to T85")
EVIDENCE: bfd7b03 added T87, which advances AC-18 and AC-31 and sits between T84 and T85. The summary's task range and T86's source range both stop at T86 and T85, so neither names T87. T86 restores AC-18's evidence line from before the revision. That line describes `stopWhileStartingEndsSSH` as T81 left it, which T87 then changes.
PROPOSAL: Write "T83 to T87" in the summary. In T86, say AC-31's evidence comes from T83, T85 and T87, and note T87's hosted pass with AC-18's restored evidence.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Sources; Tasks T87 ("which failed in CodeQL run 45459504042 on a hosted macOS runner")
EVIDENCE: This revision rests T87 on the log of GitHub Actions run 45459504042 (CodeQL, pull_request, head b1c433f; `gh run view` shows conclusion failure). Sources does not list that run. The standard says Sources lists every external page read, with the claim it supports.
PROPOSAL: Add a Sources entry linking run 45459504042: the full macOS package suite failed on a hosted macOS runner in `stopWhileStartingEndsSSH` (WebForwardsStateMachineTests.swift:477).

All four R-53 findings are addressed at bfd7b03. F-01: T87 now comes before T85 and requires the unfiltered suite to pass in the `macos-package` job on the hosted runner, though its wording has the defect in F-01 above. F-02: the held latest-mark step is gone from the AC-24 row, and the Design says per-ref serialization on main leaves a Re-run failed jobs attempt as the only late older run. F-03: the macOS package suite has its own `macos-package` check job on a macOS runner in T83, the AC-31 row and the Design, and the helper job runs on Linux and Windows. F-04: Sources and the Design credit the same-workflow arrangement to `knowledge/tag-driven-go-releases.md`, and I confirmed that page's "Same workflow or separate workflows" table defines it. `vh-adlc lint` passes. `vh-adlc gate planned` fails only on spec_review_fresh, accepted and on_feature_branch_if_set, which is expected for a revised draft reviewed in a detached worktree.

### R-55

FINDING: F-01
KIND: factual
SEVERITY: nit
WHERE: Frontmatter `covers`; Tasks T84 (file list "`docs/specs/macos-trusted-distribution.spec.md`, `docs/specs/ssm-connect.spec.md`" and done condition "no line outside this document and Git history names `test_tag`, `release.yml` or `gitversion.yml` as current")
EVIDENCE: T84 edits two other feature documents, and its done condition depends on what they say (docs/specs/macos-trusted-distribution.spec.md:167 links `../../.github/workflows/release.yml`; docs/specs/ssm-connect.spec.md:525-530 describes `gitversion.yml` and `release.yml` as current). Neither path is in `covers`, which lists SSMConnectKit/, SSMConnect/, windows/, linux/, contracts/, packaging/, project.yml, README.md, gitversion.yml, spikes/, scripts/ and .github/workflows/. R-48 F-07 added `README.md` for the same reason: T84 edits it, and `feature_tree_clean` reads `covers`. cd15a7d, applying R-48 F-10, added these two files to T84 but not to `covers`. As a result, an uncommitted T84 edit to either spec would not hold the gate, while the same edit to README.md would. This predates 6000fc2 and no earlier pass named it.
PROPOSAL: Add `docs/specs/macos-trusted-distribution.spec.md` and `docs/specs/ssm-connect.spec.md` to `covers`, or drop them from T84 and say the historical specs stay as they are.

All four R-54 findings are resolved at 6000fc2. F-01: T87 now has the fake tunnel record when its start is entered, before its delay, and the test waits for that before `stop()`. The done condition delays the public key push past 100 ms. I checked WebForwardsStateMachine.swift: `sendPublicKey` runs before the `try Task.checkCancellation()` that guards `tunnel.start`. So with the push delayed, the old fixed wait stops the task before start is entered, and no handle is recorded. With the new wait, `stop()` cancels the fake's swallowed sleep during start, and the handle is still recorded and terminated, which keeps the AC-18 property T81 added. F-02: the AC-31 row's must-fail list and T83's done condition both now include the `macos-package` job on a non-macOS runner. F-03: the Owner summary says "T83 to T87", and T86 takes AC-31's evidence from T83, T85 and T87 and notes T87's hosted pass with AC-18's evidence. F-04: Sources links CodeQL run 45459504042 with the claim it supports. I also checked version-workflow at 46a1ac93 (inputs, `tagged`/`tag`/`version` outputs, the label gate on headRefOid, the bundled-config default) and the action's bundled gitversion.yml at 8cf5869 (`chore` bumps the patch; main uses increment None). Both agree with the Design. vhco-pro/ssm-connect is public, so checks on push match conventions/delivery.md. `vh-adlc lint` passes. `vh-adlc gate planned` fails only on spec_review_fresh, accepted and on_feature_branch_if_set, as expected for a revised draft reviewed in a detached worktree. Reviewed document: /tmp/ssm-review-r55/docs/specs/cross-platform-client.spec.md.

### R-56

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 7cbe865 in /tmp/ssm-impl-r56, `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok", and `scripts/linux/test-in-containers.sh noble` passed 123 tests in 15 suites in swift:6.4.2-noble. From the job logs of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document): the helper tests passed on ubuntu-24.04 and windows-2025, the macOS package suite passed 385 tests in 48 suites on macos-26, the WPF shell tests passed 44 of 44 in the Windows job, and the Qt helper_host_test (13), shell_test (14, one skipped) and parity_test (7) passed in the Fedora 43 and Ubuntu 24.04 containers of the Linux job. In the released v0.8.0-feat-shared-swift-core.6 DEB, RPM and ZIP, SSMConnectAWSClient appears in the helper, proxy and app binaries. No shell or core source changed since 3da82a3. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25), and the row's combined drive-through of the macOS app with a Windows or Linux shell never ran; #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: No source outside tests changed since 3da82a3, and the evidence line is the one R-47 read. The ConnectionStateMachine suite, on which single-user mode rests by owner decision, passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document). Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. I did not observe the recorded multi-user Connects on macOS, Windows 11 and Ubuntu. #40 lists the unrun steps under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: The Capability preflight suite, which keeps the tunnel with the warning when the Viewer is missing, passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document), and the Helper commands and macOS parity commands suites passed in my swift:6.4.2-noble run; those fake-service tests cover only part of the row. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated with concurrent capabilities, and a Viewer-less client ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: The macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document) passed the Persisted state compatibility, ProfileStore and Attached profile files suites, including "CFG-03: Shared v1/v2 contract and migration fixtures" (3 cases), "CFG-04: Stored GUI save and re-export retain unknown optional fields" and "CFG-07: External edit races GUI Save"; my swift:6.4.2-noble run passed the attached-file consent and delete tests. So the row's test steps have passing tests (see F-02). Still unexecuted: a native conflict on Windows, where only the consent-gated save is recorded, and native attached-file saves on macOS. I did not observe the T28, T29 or T62 native runs. #40 lists the Windows conflict under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the Client SSO provider tests, and the Authorization freshness and recovery suite passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document) (T90 changed only its wait helper). Native pending-action resume, a profile change and Stop during authorization, and a check that healthy established transports keep their target and authorization context never ran. I did not observe the recorded native renewals and sign-ins. #40 lists the unrun steps under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: The BrowserBootstrap suite passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document), and my swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe" and the Zen refusals. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform, and the Fedora 43 row did not run for want of a supported browser. I did not observe the recorded Chrome and Zen runs. #40 lists the unrun steps under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the lease and proxy refusals ("An expired lease is refused before any AWS call and asks for recovery", "A lease whose owner is gone is refused before any AWS call") and the editor sleep recovery case; the Editor proxy, Rolling editor lease continuation and Original editor workspace recovery suites passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document). None of the row's native steps ran on any platform: the Windows and Linux killed-helper scenario with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Read the T87 and T90 diffs: the fake ssh tunnel counts a start before its delay and `stopWhileStartingEndsSSH` waits for it, the macOS wait helpers poll every 5 ms up to 10 seconds, and `profileChangeDuringConnectEndsTunnel` delays the instance lookup 2.5 seconds. The macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document) passed 385 tests, among them "Turning web forwards off while they start ends the ssh that start opens" (1.357 s) and "A profile change during a connect, macOS's only desktop cancel, ends the tunnel that connect started" (3.727 s); the same suite failed in run 45585768768 and blocked its version job. My swift:6.4.2-noble run passed both systemWake tests and the web forwards sleep case. The row's native Ubuntu suspend with an RTC wake alarm never ran (T65), and the w11-sandbox `powercfg /a` record does not exist. I did not observe the native kill, quit and logoff runs or T90's failing-first check on the Mac. #40 lists the suspend and the powercfg record under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: My swift:6.4.2-noble run passed the Linux adapter, SSO cache writer and attached profile file writer suites, which cover owner-only writes and refuse a symbolic link or another user's file. Nothing here changed since 3da82a3. The row's seeded synthetic secrets were never used, and cross-user access was tried natively only on Windows. I did not observe the native permission listings or the Windows second-user denial. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: The row's first two steps were observed in CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document): the complete macOS package suite passed 385 tests in 48 suites on macos-26, and the macOS app job built the app with `scripts/release.sh`, checked the compiled icon and uploaded SSMConnect-0.8.0-feat-shared-swift-core.6.zip, whose unpacked app contains no AWS SDK, CRT or Smithy module name. The documented native flows were only partly exercised (T27): readiness failure, agent rejection, editor replacement, attached profile files, cancellation and logout were not run natively, and I did not observe T27. #40 lists the unrun flows under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: In CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document) the Windows job's `Test-Package.ps1 -Install` passed its checks, including the MSI contents and notices, the WinGet manifest pinning the MSI's SHA-256 and "no custom action runs between RegisterUser and InstallFinalize", and the Linux job's `test-packages.sh` found no scriptlets and installed the RPM over an older package. These run on disposable runners and containers, not the native matrix. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing that establishes this criterion changed since 3da82a3; I read the evidence line and the T4, T5, T44, T28 and T29 records. On Fedora 43 the final native acceptance has no Viewer launch and no managed browser, Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. I did not observe the recorded feasibility and native runs. #40 lists the gaps under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: Read ci.yml at 7cbe865 and the PR #41 runs. Run 45495839464 attempt 2 (6ec3c81) and 45588343109 attempt 2 (7039406) published v0.8.0-feat-shared-swift-core.2 and .6 as prereleases, each with the ZIP, the MSI, the Fedora 43 RPM, the Ubuntu 24.04 DEB and the three checksum files; the checksum contents equal GitHub's asset digests. In run 45511732574, a `fail_job=macos` dispatch at the `[skip ci]` head eefaf59, attempt 1's macOS job failed at its start while the Windows and Linux jobs published, and attempt 2 uploaded the .4 ZIP. `gh api releases/latest` still returns v0.7.1. The RPM of .6 is version 0.8.0~feat.shared.swift.core.6-1.fc43, and `bash scripts/release/test-release-assets.sh` passed all 23 checks, including the three package-version checks (T88). The .1 prerelease has no RPM or DEB because rpmbuild failed (run 45490913011). Not executed: the Homebrew sync and installs, WinGet installs after a rerun and WinGet submission, and platform jobs finishing together; a rerun after publication rests on T21 and T26 under release.yml, with the same release-assets.sh. #40 lists the unrun steps under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: The Capability preflight suite passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document), and my swift:6.4.2-noble run passed "An unsupported Chrome is refused naming the browser after only its --version probe" and the Installation check before launch suite. I did not observe the recorded native refusals: the Windows firewall audit with its STS-first positive control, Linux under strace and macOS through its app log. Limitation: on Linux the native proof used strace with a plugin-in-place control, not the row's network namespace with a logging proxy and an STS-first build; #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: The Persisted state compatibility suite (T11) passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document). These row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: The Helper protocol suite passed in my swift:6.4.2-noble run and on the hosted runners of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document), where the Qt helper_host_test passed 13 of 13 in both Linux containers (the systemd containment tests passed 2 and skipped 7 there without systemd) and the WPF tests passed 44 of 44. These row steps were not executed natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: The AWSClient package passed 34 tests in 8 suites on ubuntu-24.04, windows-2025 and macos-15 in CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document). The Package.resolved files of SSMConnectKit and AWSClient pin only swift-asn1, swift-crypto and yams; aws-sdk-swift, aws-crt-swift and smithy-swift appear only in Tools/FixtureRecorder, the only importer of SDK modules now that `spikes/` is gone. I unpacked the released .6 DEB, RPM and macOS ZIP: no file contains AwsCommonRuntimeKit, ClientRuntime., SmithyHTTPAPI, aws-crt-swift, aws-sdk-swift or AWSSDKIdentity, while SSMConnectAWSClient appears in the helper, proxy and app as a positive control; I did not scan the MSI. The row needs every request except GetSecretValue natively on every matrix target, and no record shows GetCallerIdentity on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory"; the views, inventory and script are unchanged since R-47 saw it fail three ways on scratch copies. The macOS parity commands suite passed in my swift:6.4.2-noble run. In CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document) the WPF tests passed 44 of 44, and parity_test passed 7 of 7 with shell_test passing in both the Fedora 43 and the Ubuntu 24.04 (Qt 6.4) containers, which closes the evidence line's note that only shell_test is named on Ubuntu. Limitations: I did not observe the T62 and T66 native passes; the controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: My swift:6.4.2-noble run passed "On Windows and Linux the Viewer gets 120 seconds to read the connection file, and Connect does not wait for them", "Ending the helper removes a connection file still waiting for its window", "A connect removes connection files a killed helper left once their window has passed, and keeps younger ones", "A reconnect keeps the earlier connection file until its own window ends, even after the clock moves forward" and "The missing-Viewer message names this platform's own install". The DCVLauncher and DCVConnectionFile suites, which hold the macOS window and message, passed in the macOS package suite of CI run 45588343109 (7039406, whose tree differs from 7cbe865 only in this document). Limitation: I did not observe the native Ubuntu cold-start Connect (T52), where the Viewer started within seconds, so a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: Read ci.yml at 7cbe865: the version job calls vhco-pro/version-workflow at c30d3b5, which `gh api` resolves as tag v0.1.3, with no `with:` block; that workflow passes configFilePath empty by default to michielvha/gitversion-tag-action v7.0.5 and tags only on the default branch or when an open PR with the label has this head. `gitversion.yml` and `spikes/` are gone, and no workflow calls GitVersion or gittools. `actionlint` passed, `scripts/release/check-ci-graph.py` passed on ci.yml, and `test-release-assets.sh` passed its eight graph checks, each of the seven mutated copies failing. On PR #41 (label added 21:25:04Z): unlabelled push run 45489598354 gated tag=false and pushed no tag; 45495839464 and 45588343109 each skipped version in attempt 1 after a cancelled check job, and in attempt 2 version ran after all seven checks passed and pushed .2 and .6, whose release jobs used those tags; 45585768768's macOS package suite failed and version was skipped; dispatch 45599528915 at the tagged head 7039406 logged "Tag v0.8.0-feat-shared-swift-core.6 already exists on remote. Skipping tagging." and skipped every publishing job. Limitations: no run on main; the duplicate .3 tag at 6ec3c81 came from v0.1.2 (run 45506876260), before T89; the committed graph check misses some wrong graphs (F-01).

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py; Test Plan row AC-31; Tasks T83
EVIDENCE: In /tmp/r56scratch.mmUq I ran `yq -o=json <copy> | python3 scripts/release/check-ci-graph.py` on mutated copies of ci.yml. It exits 0 for `.jobs.aws-client.continue-on-error = true`, where a failed check job still lets version tag the commit, against AC-31's "after every check job of its run has passed". It also exits 0 for `continue-on-error: true` on the macos-package test step and for a winget gate of `needs.version.outputs.tagged == 'true' || true`. The check matches the gate as a substring and never reads `continue-on-error`. The current ci.yml is correct; this is a regression guard that passes some wrong graphs.
PROPOSAL: Fail the graph check when a check job or the macos-package test step sets `continue-on-error`, and accept a publishing job's `if` only when it is the tagged expression or that expression joined with `&&`. Add the matching mutations to test-release-assets.sh.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-14 evidence line; issue #40 AC-14 item
EVIDENCE: The AC-14 evidence says "no native or named test result records a Save race, unknown-field retention or v2 profile cross-import", and #40 lists "v1 and v2 profile cross-import, a racing Save and unknown-field retention" as never run. SSMConnectKit/Tests/SSMConnectKitTests/Services/ProfileAttachmentTests.swift holds "CFG-07: External edit races GUI Save" and "CFG-04: Stored GUI save and re-export retain unknown optional fields", and ProfileDocumentTests.swift holds "CFG-03: Shared v1/v2 contract and migration fixtures". All three passed in the macOS package suite of CI run 45588343109. The claim was already in the evidence at 3da82a3, and R-47 repeated it. No verdict changes, because Windows still has no native conflict run.
PROPOSAL: Name these tests in the AC-14 evidence line. Narrow #40's AC-14 item to the native Windows conflict and macOS native attached-file saves.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Frontmatter status_description; Context, Owner summary
EVIDENCE: status_description still says "T83 to T87 remain", but every task, T83 to T90 included, is ticked. The Owner summary still says "No acceptance criterion is ticked" and that the evidence and residuals "return in T86 once the owner reconfirms the residuals". AC-31 is now ticked and T86 is done. The summary never mentions T88 to T90: the RPM version fix, the move to version-workflow v0.1.3 after the duplicate .3 tag, and the macOS wait deadlines.
PROPOSAL: Refresh status_description and the release paragraph of the Owner summary so they give the current state and the proof from T88 to T90.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-31 evidence line
EVIDENCE: The evidence cites "runs whose checks failed or were cancelled pushed no tag (45495839464 and 45588343109 attempt 1)". In both attempts a check job was cancelled (aws-client macos-15 and aws-client windows-2025), and no check failed. The failed-check case is run 45585768768: its macOS package suite failed and version was skipped. That run is cited only under T90.
PROPOSAL: Cite run 45585768768 for the failed-check case in the AC-31 evidence.

### R-57

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 265b8ee in /tmp/ssm-impl-r57, `git diff 7cbe865 HEAD` touches only the spec, scripts/release/check-ci-graph.py and scripts/release/test-release-assets.sh, so no shell, core, helper or test source that R-56 relied on changed. I rely on R-56's record for the CI run 45588343109 suites and the released .6 artifacts. I ran these myself: `scripts/check-boundaries.sh` printed "SSMConnectDomain ok" and "SSMConnectWorkflow ok". In CI run 45615859786 at 265b8ee, "macOS package suite", "helper (ubuntu-24.04)" and both finished aws-client legs passed. The Windows legs were still running when I reviewed. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25). The row's combined drive-through of the macOS app with a Windows or Linux shell never ran, and #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865: only the spec and two release scripts changed. I rely on R-56's record. The ConnectionStateMachine suite is part of the macOS package suite, which passed again in CI run 45615859786 at 265b8ee. Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. #40 lists them under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated the flows with concurrent capabilities. A client without a Viewer ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: The evidence line now names "CFG-07: External edit races GUI Save", "CFG-04: Stored GUI save and re-export retain unknown optional fields" and "CFG-03: Shared v1/v2 contract and migration fixtures". I found them at ProfileAttachmentTests.swift:115 and :197 and at ProfileDocumentTests.swift:73. They sit in the macOS package suite, which passed in CI run 45615859786 at 265b8ee and, per R-56, in run 45588343109. #40's AC-14 item now reads "a native conflict on Windows, and native attached-file saves on macOS" (issue updated 2026-11-25T12:39:11Z), so R-56 F-02 is resolved. Those two native steps are still unexecuted, and I did not observe the T28, T29 or T62 native runs. See F-02 for the evidence line's wording.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. Natively, pending-action resume, a profile change and Stop during authorization never ran, and no check showed healthy established transports keeping their target and authorization context. #40 lists them under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. #40 lists these under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. None of the row's native steps ran: the killed-helper scenario on Windows and Linux with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record of the T87 and T90 tests. The macOS package suite holding them passed again on a hosted runner in CI run 45615859786 at 265b8ee. The native Ubuntu suspend with an RTC wake alarm (T65) never ran, and the w11-sandbox `powercfg /a` record does not exist. #40 lists both under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. No run seeded synthetic secrets, and cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record of run 45588343109. The complete macOS package suite also passed in CI run 45615859786 at 265b8ee. That run builds no app because PR #41 has no label (`gh pr view 41` shows labels [] at head 265b8ee). The documented native flows were only partly exercised in T27, and #40 lists the unrun flows under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. On Fedora 43 the final native acceptance launched no Viewer and no managed browser. Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. #40 lists these under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: I ran `bash scripts/release/test-release-assets.sh` at 265b8ee: all 26 checks passed, including ensure-release, rerun, mark-latest and the three package-version checks. The release scripts job of CI run 45615859786 printed the same 26 ok lines and "Every release check passed." The tags v0.8.0-feat-shared-swift-core.1 to .6 exist, there is no .7, and `releases/latest` is v0.7.1. Otherwise I rely on R-56's record of the PR #41 publishing runs, since ci.yml, release-assets.sh and the packaging are unchanged since 7cbe865. Not executed: the Homebrew sync and installs, WinGet installs after a rerun, WinGet submission, and platform jobs finishing at the same time. #40 lists them under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record of the preflight tests. The Capability preflight suite sits in the macOS package suite, which passed in CI run 45615859786 at 265b8ee. I did not observe the recorded native refusals. On Linux the native proof used strace with the plugin in place as the positive control, not the row's network namespace with a logging proxy and an STS-first build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. Four row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record. These steps were not executed natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record of the AWSClient suites, the resolved graphs and the scanned .6 DEB, RPM and ZIP. In CI run 45615859786 at 265b8ee, aws-client passed on ubuntu-24.04 and macos-15, and windows-2025 was still running. No record shows GetCallerIdentity sent natively on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 265b8ee, `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory". The views, inventory and shells are unchanged since 7cbe865, so I rely on R-56's record of the WPF 44/44 and Qt parity_test 7/7 results in run 45588343109. Limitations: I did not observe the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on changed since 7cbe865, so I rely on R-56's record of the helper tests. The DCVLauncher and DCVConnectionFile suites sit in the macOS package suite, which passed in CI run 45615859786 at 265b8ee. Limitation: I did not observe the native Ubuntu cold-start Connect (T52). There the Viewer started within seconds, so a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: ci.yml is unchanged since 7cbe865. Its version job calls version-workflow at c30d3b5 with no `with:` and needs aws-client, helper, macos-package and release-scripts. Every publishing job needs version and is gated on `needs.version.outputs.tagged == 'true'`; winget adds `&& github.ref_name == github.event.repository.default_branch`. At 265b8ee, `actionlint` passed, `yq -o=json .github/workflows/ci.yml | python3 scripts/release/check-ci-graph.py` exited 0, and `test-release-assets.sh` passed all 26 checks, including the three T91 mutations. The release scripts job of run 45615859786 passed the same 26 on a hosted runner. R-56 F-01 is resolved. In /tmp/r57scratch the check fails continue-on-error on the aws-client job, on the macOS suite step and as an expression on helper, and it fails a winget gate with `|| true`, a gate with `|| ` inside the `&&` operand, and a gate with `&& !cancelled()`. It passes `continue-on-error: false`. For the live label, tag and publish behavior I rely on R-56's record of runs 45489598354, 45495839464, 45588343109, 45585768768 and 45599528915, since ci.yml and the pinned workflow are unchanged. The tags still end at .6 and v0.7.1 is still latest. PR #41 has no label at 265b8ee. Limitations: run 45615859786 was still in progress, so I did not observe its version job deciding not to tag. No run has happened on main. The committed graph check still passes some wrong graphs (F-01).

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py; Test Plan row AC-31; Tasks T91
EVIDENCE: In /tmp/r57scratch I ran `yq -o=json <copy> | python3 scripts/release/check-ci-graph.py` on mutated copies of ci.yml at 265b8ee. It exits 0 for `.jobs.version.if = "always()"` and for `.jobs.version.if = "!failure()"`. With either one, the version job runs and tags after a failed check job, which breaks AC-31's "after every check job of its run has passed". It also exits 0 with `if: "false"` on the macos-package step "Test the macOS package", where the job passes without running the suite. The check reads `needs`, a check job's and its steps' `continue-on-error`, and the publishing jobs' `if`. It never reads the version job's own `if` or a check step's `if`. This gap already existed at 7cbe865, and R-56 did not name it. The current ci.yml sets neither, and every must-fail copy the row lists fails.
PROPOSAL: Make the graph check fail when the version job has an `if`, or one containing `always()`, `failure()`, `cancelled()` or `!`. Also make it fail when the macos-package step that runs the suite has an `if`. Add the matching mutations to test-release-assets.sh.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-14 evidence line
EVIDENCE: 265b8ee, applying R-56 F-02, rewrote the line's "Not established:" part. It now opens with tests that passed ("the Save race, unknown-field retention and v1/v2 cross-import are covered by ... which passed"). It then states each native gap twice: "no native conflict ran on Windows, and macOS native attached-file saves are not recorded. On Windows only the consent-gated save is recorded natively, not a conflict. macOS attached-file saves were not run natively; they rest on the ProfileStore tests (T27)."
PROPOSAL: Move the CFG-03, CFG-04 and CFG-07 sentence before "Not established:" and keep one statement of each native gap.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-31 evidence line
EVIDENCE: The line still says the graph check "rejects copies of ci.yml with a check missing from version's needs, a publishing job not needing version or lacking the tagged gate, `always()`, a non-publishing job after version, a filtered or non-macOS `macos-package` job (T83)". It does not mention T91's rejection of `continue-on-error` on check jobs and their steps, or of gates widened with `||`, although 265b8ee edited this line for R-56 F-04. R-56 F-03 and F-04 are otherwise resolved: status_description and the Owner summary now name T83 to T91, the T88 to T90 proof and AC-31 as met, and the line cites run 45585768768 for the failed-check case.
PROPOSAL: Add the continue-on-error and `||` rejections to the AC-31 evidence and cite T91 next to T83.

### R-58

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At f37072a in /tmp/ssm-impl-r58, `git diff 7cbe865 HEAD --stat` touches only the spec, scripts/release/check-ci-graph.py and scripts/release/test-release-assets.sh. No shell, core, helper or test source that R-56 and R-57 relied on has changed, so I rely on their records. I ran these myself: `bash scripts/check-boundaries.sh` printed "boundary: SSMConnectDomain ok" and "boundary: SSMConnectWorkflow ok". In CI run 45616910476 at f37072a, aws-client on ubuntu-24.04 and macos-15 and helper (ubuntu-24.04) passed. The Windows legs were still running and the macOS package suite was still queued when I reviewed. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25). The row's combined drive-through of the macOS app with a Windows or Linux shell never ran, and #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. #40 lists them under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated the flows with concurrent capabilities. A client without a Viewer ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: f37072a rewrote the evidence line. The CFG-03, CFG-04 and CFG-07 sentence now comes before "Not established:", and each native gap is stated once: "on Windows only the consent-gated save is recorded natively, not a conflict; macOS attached-file saves were not run natively and rest on the ProfileStore tests (T27)". R-57 F-02 is resolved. No test or source changed, so I rely on R-56's and R-57's records of the suites. The native Windows conflict and the native macOS attached-file saves are still unexecuted, and #40 lists them under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. Natively, pending-action resume, a profile change and Stop during authorization never ran, and no check showed that healthy established transports keep their target and authorization context. #40 lists them under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. #40 lists these under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. None of the row's native steps ran: the killed-helper scenario on Windows and Linux with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records of the T87 and T90 tests and their hosted passes. The native Ubuntu suspend with an RTC wake alarm (T65) never ran, and the w11-sandbox `powercfg /a` record does not exist. #40 lists both under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. No run seeded synthetic secrets, and cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of run 45588343109 and R-57's record. The macOS package suite of CI run 45616910476 at f37072a was still queued. That run builds no app, because PR #41 has no label (`gh pr view 41` shows labels [] at head f37072a). The documented native flows were only partly exercised in T27, and #40 lists the flows that never ran under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and the packaging is unchanged, so I rely on R-56's and R-57's records. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. On Fedora 43 the final native acceptance launched no Viewer and no managed browser. Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. #40 lists these under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: I ran `bash scripts/release/test-release-assets.sh` at f37072a: all 30 checks passed, including ensure-release, rerun, mark-latest and the three package-version checks, and it printed "Every release check passed." The release scripts job of CI run 45616910476 printed the same 30 ok lines. The tags run from v0.8.0-feat-shared-swift-core.1 to .6, with no .7, and `releases/latest` is v0.7.1. ci.yml, release-assets.sh and the packaging are unchanged since 7cbe865, so for the PR #41 publishing runs I rely on R-56's record. Never executed: the Homebrew sync and installs, WinGet installs after a rerun, WinGet submission, and platform jobs finishing at the same time. #40 lists them under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records of the Capability preflight tests in the macOS package suite. I did not observe the recorded native refusals. On Linux the native proof used strace with the plugin in place as the positive control, not the row's network namespace with a logging proxy and an STS-first build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. Four row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records. These steps never ran natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of the AWSClient suites, the resolved graphs and the scanned .6 DEB, RPM and ZIP. In CI run 45616910476 at f37072a, aws-client passed on ubuntu-24.04 and macos-15, and windows-2025 was still running. No record shows GetCallerIdentity sent natively on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At f37072a, `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory". The views, the inventory and the shells are unchanged since 7cbe865, so for the WPF 44/44 and Qt parity_test 7/7 results in run 45588343109 I rely on R-56's record. Limitations: I did not observe the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's and R-57's records of the DCVLauncher and DCVConnectionFile helper tests. Limitation: I did not observe the native Ubuntu cold-start Connect (T52). There the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: ci.yml is unchanged since 7cbe865. Its version job has no `if` and no `with:`, needs aws-client, helper, macos-package and release-scripts, and calls version.yml at c30d3b5. The v0.1.3 tag object f217017 points to c30d3b5, and at that commit `config-file-path` defaults to empty and the tag gate is the default branch or the labelled open PR head. Every publishing job needs version and is gated on `needs.version.outputs.tagged == 'true'`; winget adds the default-branch condition. gitversion.yml and spikes/ are absent, and no workflow calls gittools. At f37072a, `actionlint` exited 0, `yq -o=json .github/workflows/ci.yml | python3 scripts/release/check-ci-graph.py` exited 0, and `test-release-assets.sh` passed all 30 checks, including T92's four mutations: always() and !failure() on version, and if: false on the macOS suite step and on the AWS client test step. The release scripts job of run 45616910476 printed the same 30 ok lines. R-57 F-01 is resolved. R-57 F-03 is resolved too: the evidence line now names the T91 and T92 rejections. R-57's run 45615859786 at 265b8ee ended cancelled with version skipped, after Windows check jobs were cancelled. For the live label, tag and publish behavior I rely on R-56's record of runs 45489598354, 45495839464, 45588343109, 45585768768 and 45599528915, because ci.yml and the pinned workflow are unchanged. The tags still end at .6, v0.7.1 is still latest, and PR #41 has no label at f37072a. Limitations: run 45616910476 had not reached its version job, so I did not observe it decide not to tag. No run has happened on main. The graph check still passes the wrong graphs in F-01 and F-02. The current ci.yml contains neither defect.

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py; Test Plan row AC-31; Tasks T92; Acceptance Criteria AC-31 evidence line
EVIDENCE: This is the one remaining way a copy of ci.yml lets the version job tag a commit whose checks did not pass: a check job passes even though its test fails or never runs, and the graph check accepts it. In /tmp/r58scratch I piped mutated copies of ci.yml at f37072a through `yq -o=json <copy> | python3 -I scripts/release/check-ci-graph.py`. Each of these exits 0, and actionlint passes each one. (1) The macOS suite step with `run: "set +e\nswift test --package-path SSMConnectKit\ntrue\n"`. (2) The same step with `shell: bash {0}` and a trailing `echo done` line. (3) Job-level `defaults.run.shell: bash {0}` on macos-package with the same trailing line. (4) `swift test --package-path SSMConnectKit/AWSClient || true` on the AWS client step. (5) The release-scripts test step replaced by `run: "true"`. (6) The helper test step deleted. The check's only content test is the regex `^\s*swift test --package-path SSMConnectKit\s*$` with re.M. That regex matches one line anywhere in the macOS step, whatever the step's exit status. Nothing checks the commands of aws-client, helper or release-scripts. The `if` test from T92 covers only `run` steps, so a test moved into a `uses:` step with `if: false` would also pass. In each variant a failing test leaves its job green and the version job tags. That breaks the Design's "a failing macOS test blocks the tag", which T92's stated aim ("an `if` that skips a check's test") also targets. R-57 F-01 found the `if: false` form of this gap, and T92 closed only that form.
PROPOSAL: Close the whole class in one change: have the check require each check job's test step to have exactly its expected `run` text, with no `shell` override and no workflow or job `defaults.run`. Allow an `if` only on the two named Swift setup `uses:` steps, and add mutations for the masked macOS step, `|| true` and a deleted test step. If the owner prefers not to pin commands, state this limit in the AC-31 evidence and in T92 instead.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py; Test Plan row AC-31; Acceptance Criteria AC-31 ("a release publishes only the tag its own run pushed")
EVIDENCE: This is the one remaining way a copy of ci.yml lets something publish without the tagged gate: the check classifies jobs by name only, so a job outside the six named publishing jobs is treated as a check and may publish before the tag. In /tmp/r58scratch the graph check exits 0, and actionlint passes, for each of these. (1) A new job `extra` with `permissions: contents: write` running `gh release create v9.9.9`, added to version's needs. (2) release-scripts given `permissions: contents: write` plus a `gh release upload` step. (3) Workflow-level `permissions: contents: write` plus a `gh release create` step in release-scripts. (4) release-scripts with `environment: winget`, reading `secrets.WINGET_TOKEN`. Each one runs before the version job, with no tagged gate, and can create or change a release of a tag the run did not push. The check never reads `permissions`, `environment` or `secrets` on check jobs or at workflow level. The current ci.yml has `permissions: contents: read` at workflow level, and no check job grants itself more.
PROPOSAL: Make the check fail when the workflow-level `permissions` is anything but `contents: read`, and when any check job sets `permissions` with a write scope or `write-all`, sets an `environment`, or references `secrets.`. Add one mutation for a write-permission check job.

### R-59

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 2e8261b in /tmp/ssm-impl-r59, `git diff 7cbe865 HEAD --stat` touches only the spec, scripts/release/check-ci-graph.py and scripts/release/test-release-assets.sh. `git diff 7cbe865 HEAD --stat -- .github packaging SSMConnectKit windows linux scripts/release/release-assets.sh` is empty. No shell, core, helper or test source that R-56 to R-58 relied on has changed, so I rely on their records. I ran `bash scripts/check-boundaries.sh` myself: it printed "boundary: SSMConnectDomain ok" and "boundary: SSMConnectWorkflow ok". In CI run 45622821370 at 2e8261b, aws-client (ubuntu-24.04) and helper (ubuntu-24.04) passed. The macOS and Windows legs were still running or queued when I reviewed. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25). The row's combined drive-through of the macOS app with a Windows or Linux shell never ran, and #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. #40 lists them under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated the flows with concurrent capabilities. A client without a Viewer ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and the AC-14 evidence line is unchanged since R-58, so I rely on R-56 to R-58. The native Windows conflict and the native macOS attached-file saves are still unexecuted, and #40 lists them under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. Natively, pending-action resume, a profile change and Stop during authorization never ran, and no check showed that healthy established transports keep their target and authorization context. #40 lists them under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. #40 lists these under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. None of the row's native steps ran: the killed-helper scenario on Windows and Linux with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58 for the T87 and T90 tests and their hosted passes. The native Ubuntu suspend with an RTC wake alarm (T65) never ran, and the w11-sandbox `powercfg /a` record does not exist. #40 lists both under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. No run seeded synthetic secrets, and cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of run 45588343109 and on R-57 and R-58. The macOS package suite of CI run 45622821370 at 2e8261b was still running when I reviewed. That run builds no app, because PR #41 has no label (`gh pr view 41` shows labels [] at head 2e8261b). The documented native flows were only partly exercised in T27, and #40 lists the flows that never ran under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and the packaging is unchanged (empty diff for packaging/, windows/ and linux/), so I rely on R-56 to R-58. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. On Fedora 43 the final native acceptance launched no Viewer and no managed browser. Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. #40 lists these under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: I ran `bash scripts/release/test-release-assets.sh` at 2e8261b: all 34 checks passed, including ensure-release, rerun, mark-latest and the three package-version checks, and it printed "Every release check passed." The release scripts job of CI run 45622821370 passed (its log was not yet readable because the run was in progress). The tags run from v0.8.0-feat-shared-swift-core.1 to .6, with no .7, and `releases/latest` is v0.7.1. ci.yml, release-assets.sh and the packaging are unchanged since 7cbe865, so for the PR #41 publishing runs I rely on R-56's record. Never executed: the Homebrew sync and installs, WinGet installs after a rerun, WinGet submission, and platform jobs finishing at the same time. #40 lists them under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58 for the Capability preflight tests in the macOS package suite. I did not observe the recorded native refusals. On Linux the native proof used strace with the plugin in place as the positive control, not the row's network namespace with a logging proxy and an STS-first build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. Four row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58. These steps never ran natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of the AWSClient suites, the resolved graphs and the scanned .6 DEB, RPM and ZIP. In CI run 45622821370 at 2e8261b, aws-client passed on ubuntu-24.04; the macos-15 and windows-2025 legs were still running. No record shows GetCallerIdentity sent natively on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 2e8261b, `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory". The views, the inventory and the shells are unchanged since 7cbe865, so for the WPF 44/44 and Qt parity_test 7/7 results in run 45588343109 I rely on R-56's record. Limitations: I did not observe the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-58 for the DCVLauncher and DCVConnectionFile helper tests. Limitation: I did not observe the native Ubuntu cold-start Connect (T52). There the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: ci.yml is unchanged since 7cbe865. Its workflow permissions are `contents: read`. Its version job has no `if`, needs aws-client, helper, macos-package and release-scripts, and calls version.yml at c30d3b5 (v0.1.3) with no `with:`. Every publishing job needs version and is gated on `needs.version.outputs.tagged == 'true'`; winget adds the default-branch condition. No check job sets permissions, an environment or a secret. At 2e8261b, `actionlint` exited 0, `yq -o=json .github/workflows/ci.yml | python3 scripts/release/check-ci-graph.py` exited 0, and `test-release-assets.sh` passed all 34 checks, including T93's four new mutations. In a scratch directory outside the repo, I ran f37072a's check-ci-graph.py on those four copies (workflow `contents: write`, release-scripts with `contents: write`, with `environment: winget`, and with a step reading `secrets.WINGET_TOKEN`). Each one exited 0. The new script fails each one, naming the permission, the environment or the secret. This confirms T93's "first passed" evidence. I also checked `write-all` and `id-token: write` on a check job, and the new script rejects both. R-58 F-02 is resolved, apart from the narrower secret-reference gap in F-01 below. R-58 F-01 is resolved as the owner decided: T93, the AC-31 evidence line ("By owner decision, what each test command does is guarded by code review, not by the check") and the Sources entry dated 2026-11-25 all state the limit, and the script's comment repeats it. For the live label, tag and publish behavior I rely on R-56's record of runs 45489598354, 45495839464, 45588343109, 45585768768 and 45599528915, because ci.yml and the pinned workflow are unchanged. The tags still end at .6, v0.7.1 is still latest, and PR #41 has no label at 2e8261b. `vh-adlc lint` passed. `vh-adlc gate complete` failed only on impl_review_fresh (covered-changed, which this pass addresses) and on on_feature_branch_if_set (the review worktree is detached). Limitation: when I reviewed, CI run 45622821370 had not reached the version job.

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py (the `"secrets." in json.dumps(jobs[n])` test and the comment above the permissions block); Tasks T93 ("references `secrets.`"); Acceptance Criteria AC-31 evidence line ("a check job with a write permission, an environment or a secret (T93)")
EVIDENCE: The secret rule matches only the dotted text `secrets.`, so other ways for a check job to read secrets pass the graph check. In a scratch directory outside the repo, I made three copies of ci.yml at 2e8261b and ran each through `yq -o=json <copy> | python3 -I scripts/release/check-ci-graph.py`. All three exited 0, and actionlint exited 0 on each. (1) A release-scripts step env `TOKEN: ${{ secrets['WINGET_TOKEN'] }}`. (2) A release-scripts step env `ALL: ${{ toJSON(secrets) }}`. (3) A new check job, added to version's needs, that calls a reusable workflow with `secrets: inherit`. So the AC-31 evidence's claim that the check rejects "a check job with ... a secret" is broader than what the script does. Case (3) is what the delivery lens forbids: conventions/delivery.md, Workflows and permissions, says "Do not pass all secrets when none are required" and "Check jobs receive no tagging or signing keys". Nothing is exposed today. `gh secret list -R vhco-pro/ssm-connect` lists no repository secret, the organization secret list for the repository is empty, and the only secret, WINGET_TOKEN, sits in the winget environment, which the environment rule already blocks. The gap opens as soon as a repository or organization secret is added. This is not about test-command masking. All other permission and gate cases I tried are rejected: workflow permissions other than `contents: read`, a check job's write scope, `write-all`, `id-token: write` and an environment.
PROPOSAL: Match the word `secrets` rather than `secrets.`, for example `re.search(r"\bsecrets\b", json.dumps(jobs[n]))`, which catches the dot, bracket and `toJSON(secrets)` forms and a job-level `secrets:` key. I checked that this rejects all three copies above and the existing `secrets.WINGET_TOKEN` copy, and accepts the real ci.yml. Add one mutation for the bracket form or `secrets: inherit`, and word T93 and the AC-31 evidence to match.

### R-60

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 9e2e601 in /tmp/ssm-impl-r60, `git diff 7cbe865 HEAD --stat -- .github packaging SSMConnectKit windows linux scripts/release/release-assets.sh` is empty. `git diff 2e8261b HEAD --stat` touches only the spec, scripts/release/check-ci-graph.py and scripts/release/test-release-assets.sh. No shell, core, helper or test source that R-56 to R-59 relied on has changed, so I rely on their records. I ran `bash scripts/check-boundaries.sh` myself: it printed "boundary: SSMConnectDomain ok" and "boundary: SSMConnectWorkflow ok". In CI run 45623815605 at 9e2e601, aws-client (ubuntu-24.04) passed. The helper, Windows and macOS legs were still running or queued when I reviewed. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25). The row's combined drive-through of the macOS app with a Windows or Linux shell never ran, and #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865 (the diff above is empty), so I rely on R-56 to R-59. Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. #40 lists them under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated the flows with concurrent capabilities. A client without a Viewer ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and 9e2e601 did not touch the AC-14 evidence line, so I rely on R-56 to R-59. The native Windows conflict and the native macOS attached-file saves are still unexecuted, and #40 lists them under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. Natively, pending-action resume, a profile change and Stop during authorization never ran, and no check showed that healthy established transports keep their target and authorization context. #40 lists them under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. #40 lists these under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. None of the row's native steps ran: the killed-helper scenario on Windows and Linux with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59 for the T87 and T90 tests and their hosted passes. In run 45622821370 at 2e8261b, which was later cancelled, the macOS package suite completed with success. The native Ubuntu suspend with an RTC wake alarm (T65) never ran, and the w11-sandbox `powercfg /a` record does not exist. #40 lists both under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. No run seeded synthetic secrets, and cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of run 45588343109 and on R-57 to R-59. The macOS package suite passed in run 45622821370 at 2e8261b before that run was cancelled. At 9e2e601 (run 45623815605) the suite was still queued. Neither run builds an app, because PR #41 has no label: `gh pr view 41` shows labels [] at head 9e2e601. T27 exercised the documented native flows only in part, and #40 lists the flows that never ran under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and packaging/, windows/ and linux/ are unchanged (empty diff), so I rely on R-56 to R-59. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. On Fedora 43 the final native acceptance launched no Viewer and no managed browser. Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. #40 lists these under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: I ran `bash scripts/release/test-release-assets.sh` at 9e2e601. All 36 checks printed ok, including ensure-release, rerun, mark-latest and the three package-version checks, and it printed "Every release check passed." The release scripts job of CI run 45623815605 at 9e2e601 completed with success; its log was not readable yet because the run was in progress. `git ls-remote --tags origin 'v0.8.0*'` ends at v0.8.0-feat-shared-swift-core.6, with no .7. ci.yml, release-assets.sh and the packaging are unchanged since 7cbe865, so for the PR #41 publishing runs I rely on R-56's record. Never executed: the Homebrew sync and installs, WinGet installs after a rerun, WinGet submission, and platform jobs finishing at the same time. #40 lists them under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59 for the Capability preflight tests in the macOS package suite. I did not observe the recorded native refusals. On Linux the native proof used strace, with the plugin in place as the positive control. It did not use the row's network namespace with a logging proxy and an STS-first build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. Four row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59. These steps never ran natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of the AWSClient suites, the resolved graphs and the scanned .6 DEB, RPM and ZIP. In CI run 45623815605 at 9e2e601, aws-client passed on ubuntu-24.04. The windows-2025 leg was in progress and the macos-15 leg queued. No record shows GetCallerIdentity sent natively on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 9e2e601, `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory". The views, the inventory and the shells are unchanged since 7cbe865, so for the WPF 44/44 and Qt parity_test 7/7 results in run 45588343109 I rely on R-56's record. Limitations: I did not observe the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-59 for the DCVLauncher and DCVConnectionFile helper tests. Limitation: I did not observe the native Ubuntu cold-start Connect (T52). There the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: ci.yml is unchanged since 7cbe865 (empty diff for .github), and its top-level keys are only name, on, permissions, concurrency and jobs. At 9e2e601, `actionlint` exited 0, `yq -o=json .github/workflows/ci.yml | python3 scripts/release/check-ci-graph.py` exited 0, and `test-release-assets.sh` passed all 36 checks, including T94's two new ones: "a check job reading a secret by index fails the graph check" and "a check job inheriting every secret fails the graph check". R-59 F-01 is resolved. In a scratch directory outside the repo, I ran 2e8261b's check-ci-graph.py on three copies: one with `${{ secrets['WINGET_TOKEN'] }}`, one with `${{ toJSON(secrets) }}` and one with a check job using `secrets: inherit`. The old script exited 0 on each and the new one exited 1 on each, which confirms T94's "previously accepted" evidence. The new script also rejects the double-quoted index form and a check job that passes an explicit `secrets:` map. The case it still misses is in F-01 below. In run 45622821370 at 2e8261b, the run was cancelled before every check had finished, and version shows "skipped" with no new tag. That again shows that an incomplete check set pushes no tag. For the live label, tag and publish behavior I rely on R-56's record of runs 45489598354, 45495839464, 45588343109, 45585768768 and 45599528915, because ci.yml and the pinned workflow are unchanged. The tags still end at .6. PR #41 has labels [] at head 9e2e601, and run 45623815605 at 9e2e601 had not reached version when I reviewed. `vh-adlc lint` passed. `vh-adlc gate complete` failed only on impl_review_fresh (covered-changed, which this pass addresses) and on on_feature_branch_if_set (the review worktree is detached). The criterion holds for ci.yml as it stands; F-01 concerns how far the regression check reaches.

FINDING: F-01
KIND: factual
SEVERITY: should-fix
WHERE: scripts/release/check-ci-graph.py (the `re.search(r"\bsecrets\b", json.dumps(jobs[n]))` rule, its comment, and the comment above the permissions block: "a check job never asks for more, an environment or a secret"); Tasks T93 and T94; Acceptance Criteria AC-31 evidence line ("a check job with a write permission, an environment or any reference to secrets (T93, T94)")
EVIDENCE: The secret rule now catches the forms R-59 named. Three ways for a check job to receive a secret still pass the graph check. In a scratch directory outside the repo, I put copies of ci.yml at 9e2e601 through `yq -o=json <copy> | python3 -I scripts/release/check-ci-graph.py`, and each of these exited 0. (1) Workflow-level `env: {T: "${{ secrets.WINGET_TOKEN }}"}`. The script inspects only `jobs[n]`, but a workflow-level env reaches every job, so every check job gets it. actionlint exited 0. (2) A release-scripts step env `T: ${{ SECRETS.WINGET_TOKEN }}`. The regex is case-sensitive. actionlint exited 0, and in a control run with `SECRETZ` it reported 'undefined variable "SECRETZ". available variables are ... "secrets"', so actionlint treats `SECRETS` as the secrets context. I did not run this on GitHub. (3) A new check job `lint-check: {uses: ./.github/workflows/lint.yml}`, added to version's needs, where lint.yml (`on: workflow_call`) has a job with `environment: winget` that reads `secrets.WINGET_TOKEN`. The script reads only ci.yml, so it never sees the called workflow's environment. actionlint exited 0 on the pair. Case (3) reaches the one secret that exists today. `gh api .../environments` shows winget restricted by a branch policy to `main`, and `gh secret list --env winget` lists WINGET_TOKEN. So on `main` such a check job would receive the WinGet token, which conventions/delivery.md (Workflows and permissions) forbids: "Check jobs receive no tagging or signing keys". Cases (1) and (2) would expose a secret only once a repository or organization secret exists; `gh secret list -R vhco-pro/ssm-connect` lists none. None of the three is test-command content: each is a workflow key or expression of the kind the owner's T93 decision puts in the check's scope. I found no remaining permission or gate gap. The workflow permissions are pinned to exactly `contents: read`; a check job's `write`, `write-all` and `environment` are rejected; and the gate, `||`, `if` and continue-on-error rules behave as T91 to T93 record.
PROPOSAL: Make the match case-insensitive (`re.I`), apply it to the workflow outside `jobs` as well (at least `env`), and reject a check job that calls a reusable workflow (`uses:` at job level), or check the local workflow it calls for `environment` and secrets. Add one mutation for each case, and word T94 and the AC-31 evidence to match what the script then rejects.

### R-61

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: In /tmp/ssm-impl-r61 at 11ad57a, `git diff --stat 7cbe865 11ad57a -- . ':!docs'` touches only scripts/release/check-ci-graph.py and scripts/release/test-release-assets.sh. No shell, core, helper, packaging or ci.yml source has changed, so I rely on R-56 to R-60. I ran `bash scripts/check-boundaries.sh` myself: it printed "boundary: SSMConnectDomain ok" and "boundary: SSMConnectWorkflow ok". In CI run 45624865449 at 11ad57a, aws-client passed on ubuntu-24.04 and macos-15, helper passed on ubuntu-24.04, and the macOS package suite passed. The windows-2025 legs were still running when I reviewed. Limitations: I did not observe T27's macOS menu run or the native WPF and Qt drive-throughs (T20, T25). The row's combined drive-through of the macOS app with a Windows or Linux shell never ran, and #40 lists it under AC-11.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865 (the product diff above is empty), so I rely on R-56 to R-60. Native readiness failure and retry, agent rejection with no shared-identity fallback, and authenticated Viewer access on Fedora 43 never ran on any platform. #40 lists them under AC-12.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. No run used a target with no DCV server or desktop, counted zero password, provisioning and Viewer operations, or repeated the flows with concurrent capabilities. A client without a Viewer ran only on macOS and Fedora 43. #40 lists these under AC-13.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and 11ad57a did not touch the AC-14 evidence line, so I rely on R-56 to R-60. The native Windows conflict and the native macOS attached-file saves are still unexecuted, and #40 lists them under AC-14.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. Natively, pending-action resume, a profile change and Stop during authorization never ran, and no check showed that healthy established transports keep their target and authorization context. #40 lists them under AC-15.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. Policy and ownership refusal and the transport-loss fail-closed scenario never ran on any platform. The Fedora 43 row did not run because no supported browser is installed there. #40 lists these under AC-16.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. None of the row's native steps ran: the killed-helper scenario on Windows and Linux with unsaved content, concurrent windows, dirty buffers, confirmed replacement, reopening the original workspace authority and the host-key check. #40 lists them under AC-17.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60 for the T87 and T90 tests. The macOS package suite holding them passed again on a hosted runner in CI run 45624865449 at 11ad57a. The native Ubuntu suspend with an RTC wake alarm (T65) never ran, and the w11-sandbox `powercfg /a` record does not exist. #40 lists both under AC-18.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. No run seeded synthetic secrets, and cross-user access was tried natively only on Windows. #40 lists both gaps under AC-19.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of run 45588343109 and on R-57 to R-60. The macOS package suite passed in run 45624865449 at 11ad57a. That run builds no app, because PR #41 has no label: `gh pr view 41` shows labels [] at head 11ad57a. T27 exercised the documented native flows only in part, and #40 lists the flows that never ran under AC-20.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, and packaging/, windows/ and linux/ are unchanged, so I rely on R-56 to R-60. None of these row steps ran: the Linux upgrade and removal with a connected prior version, the paused helper-only and plugin-only upgrades, a helper swapped between check and start, the forced failed .rpm and .deb install with its reinstall repair, a winget install of the final MSI, and recorded artifact hashes. #40 lists them under AC-21.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. On Fedora 43 the final native acceptance launched no Viewer and no managed browser. Ubuntu's VS Code ran only with `--ozone-platform=wayland` in a headless session, and the Ubuntu suspend never ran. #40 lists these under AC-23 and AC-18.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: untested
EVIDENCE: I ran `bash scripts/release/test-release-assets.sh` at 11ad57a. All 39 checks printed ok, including ensure-release, rerun, mark-latest and the three package-version checks, and it printed "Every release check passed." The release scripts job of CI run 45624865449 at 11ad57a passed and its log shows the same 39 ok lines. The tags still end at v0.8.0-feat-shared-swift-core.6 and v0.7.1 is still the latest release. ci.yml, release-assets.sh and the packaging are unchanged since 7cbe865, so for the PR #41 publishing runs I rely on R-56's record. Never executed: the Homebrew sync and installs, WinGet installs after a rerun, WinGet submission, and platform jobs finishing at the same time. #40 lists them under AC-24.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60 for the Capability preflight tests in the macOS package suite, which passed again in run 45624865449 at 11ad57a. I did not observe the recorded native refusals. On Linux the native proof used strace, with the plugin in place as the positive control. It did not use the row's network namespace with a logging proxy and an STS-first build. #40 lists that under AC-25.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. Four row steps are still not recorded: a byte comparison of the restored app and Application Support folders, the preferences comparison right after `defaults import`, 0.7.1 reading the build's browser routing and ownership records, and 0.7.1's consent, conflict and restore behavior after the rollback. #40 lists all four under AC-26.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60. These steps never ran natively: on Linux, the absence of a named pipe or socket, a second launch focusing the first and a helper-only kill; on either platform, a helper kill during an established transport and a count of exactly one StartSession. #40 lists them under AC-27.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: untested
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56's record of the AWSClient suites, the resolved graphs and the scanned .6 DEB, RPM and ZIP. In CI run 45624865449 at 11ad57a, aws-client passed on ubuntu-24.04 and macos-15; the windows-2025 leg was still running. No record shows GetCallerIdentity sent natively on Fedora 43 or Ubuntu 24.04. #40 lists the gap under AC-28.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 11ad57a, `node scripts/check-macos-parity.mjs` printed "macOS parity: 107 controls, all in the inventory". The views, the inventory and the shells are unchanged since 7cbe865, so for the WPF 44/44 and Qt parity_test 7/7 results in run 45588343109 I rely on R-56's record. Limitations: I did not observe the T62 and T66 native passes. The controls the row exempts by owner decision rest on the parity and helper tests.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: Nothing this criterion rests on has changed since 7cbe865, so I rely on R-56 to R-60 for the DCVLauncher and DCVConnectionFile helper tests. Limitation: I did not observe the native Ubuntu cold-start Connect (T52). There the Viewer started within seconds, so the case of a Viewer that takes close to 120 seconds rests on the helper test.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: met
EVIDENCE: ci.yml is unchanged since 7cbe865. Its workflow permissions are exactly `contents: read`. The four check jobs (aws-client, helper, macos-package, release-scripts) set no permissions, environment, `uses` or secret. The version job has no `if` and no `with:`, needs all four, and calls version.yml at c30d3b5. At that commit the tag gate is `!dry-run && (default branch || labelled open PR head)`, `preview-label` defaults to `release:preview` and `config-file-path` defaults to empty. Every publishing job needs version and is gated on `needs.version.outputs.tagged == 'true'`; winget adds the default-branch condition and alone uses the winget environment and `secrets.WINGET_TOKEN`. At 11ad57a, `actionlint` exited 0, `yq -o=json .github/workflows/ci.yml | python3 -I scripts/release/check-ci-graph.py` exited 0, and `test-release-assets.sh` passed all 39 checks, including T95's three new ones. The release scripts job of CI run 45624865449 at 11ad57a printed the same 39 ok lines. R-60 F-01 is resolved. In a scratch directory outside the repo I ran 85c971f's check-ci-graph.py and 11ad57a's on mutated copies of ci.yml. A workflow-level env reading `secrets.WINGET_TOKEN`, a release-scripts step reading `SECRETS.WINGET_TOKEN`, a check job calling `./.github/workflows/preview.yml`, a helper job env with `Secrets["WINGET_TOKEN"]`, and the version job passing `secrets:` each exited 0 on the old script and 1 on the new one, naming the secret or the reusable workflow. This confirms T95's "first passed" evidence. A secret in the winget job still passes, as intended. A check job asking for `id-token: write` is still rejected. The T95 comment and evidence state the check's boundary (it reads only ci.yml). For the live label, tag and publish behavior I rely on R-56's record of runs 45489598354, 45495839464, 45588343109, 45585768768 and 45599528915, because ci.yml and the pinned workflow are unchanged. The tags still end at .6, v0.7.1 is still latest, and PR #41 has labels [] at head 11ad57a. `vh-adlc lint` passed. `vh-adlc gate complete` failed only on impl_review_fresh (covered-changed, which this pass addresses) and on_feature_branch_if_set (the review worktree is detached). Limitation: run 45624865449 had not reached its version job when I reviewed. The criterion holds for ci.yml as it stands; F-01 concerns how far the regression check reaches.

FINDING: F-01
KIND: judgement
SEVERITY: nit
WHERE: scripts/release/check-ci-graph.py (the version job block, which checks only `uses` and `if`); Test Plan row AC-31; Acceptance Criteria AC-31 evidence line
EVIDENCE: This is the one gap I found inside ci.yml itself. The graph check never reads the version job's `with:`. At c30d3b5, version.yml takes `dry-run`, `preview-label`, `config-file-path` and `release-app-client-id` as inputs. `preview-label` is the label half of the tag gate, and `config-file-path` replaces the bundled GitVersion configuration. A copy of ci.yml with `.jobs.version.with = {"preview-label": "other"}` exits 0 from both the 85c971f and the 11ad57a check. A label that many PRs carry (Renovate's, for example) would tag every such branch, and AC-31 limits tagging to `release:preview`. The version job's permissions are not pinned either (today `contents: write, pull-requests: read`). This is not a should-fix. The Test Plan's manual step confirms no `config-file-path`, the labelled live run would fail to tag under another label, and ci.yml today has no `with:`. So the proof does not pass on such a wrong implementation. The gap is only how far the committed regression guard reaches for later edits. It is not test-command content, and it is not inside a called workflow.
PROPOSAL: Have the check fail when the version job has a `with:` (or any input other than an allowed list) or permissions other than `contents: write, pull-requests: read`, and add one mutation. Alternatively, leave it and state in the AC-31 evidence that the check does not cover version-workflow inputs.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria AC-31 evidence line
EVIDENCE: 11ad57a reworded the line and dropped the separator. It now reads "and workflow permissions other than `contents: read` a check job with a write permission or an environment, a check job calling a reusable workflow, or any reference to secrets". The 85c971f text had "other than `contents: read` or a check job with ...". The list now reads as one run-on item.
PROPOSAL: Restore the separator: "workflow permissions other than `contents: read`, a check job with a write permission or an environment, ...".

### R-62

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Context / Owner summary, browser support and preservation exceptions; Design / Behavior, identity and local state:612-624; Acceptance Criteria / AC-16 evidence, AC-20; Test Plan / AC-16; AGENTS.md / macOS preservation exceptions
EVIDENCE: Design requires each browser to be pinned to the exact tested version, with other versions unavailable. The reviewed BrowserBootstrap.swift:21-26 instead accepts Chrome and Zen by product and mode without checking version. BrowserBootstrapTests.swift:52-63 explicitly requires versions 999.0.0.1 and 999.0b to remain supported, and README.md:231-234 advertises support across installed macOS versions. AC-16's proof still assumes platform pins, while the preservation contract lists only four exceptions. These sources define different support policies.
PROPOSAL: Reconcile the macOS browser-version contract and its proof with the reviewed source. If broader support requires changing the repository's preservation instructions, raise that change as an owner judgement question before revising them.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Design / Windows and Linux parity with the macOS interface:775-785; Test Plan / AC-29
EVIDENCE: The document says an unknown control type cannot escape the inventory check. scripts/check-macos-parity.mjs recognizes finite KNOWN and UNKNOWN lists. In a temporary copy, adding a PhotosPicker directly inside ProfileEditorView's Form left the check passing: exit 0, "macOS parity: 107 controls, all in the inventory". This only widens an already reviewed source-text pattern: the AC-29 row at R-55's reviewed commit 6000fc2 matches the current row, and that pass raised no finding against it.
PROPOSAL: Keep this widening listed under the convention's nit rule. A later guard revision can add the demonstrated control as a must-fail case and qualify the claimed detection boundary.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria / AC-31 evidence:1082
EVIDENCE: The list reads "workflow permissions other than `contents: read` a check job with a write permission or an environment". A separator is missing between the workflow-permissions case and the check-job case.
PROPOSAL: Insert a comma after `contents: read`.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Frontmatter / covers; Tasks / T84:1377
EVIDENCE: T84 names docs/specs/macos-trusted-distribution.spec.md and docs/specs/ssm-connect.spec.md as edited files and includes their wording in its done condition. Neither path appears in covers, so the declared coverage omits two task-owned documents.
PROPOSAL: Include both documents in covers when reconciling the normative baseline, or remove their maintenance from T84 if it belongs to separate work.

### R-63

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design / Behavior, identity and local state; Acceptance Criteria / AC-19 and its evidence; Test Plan / AC-19; Tasks / T27, T28, T29 credential searches
EVIDENCE: SSMSessionResponse.swift:13-20 includes TokenValue in pluginSessionJSON(). PluginArguments.swift:17 places that JSON directly in argv, and ProcessTunnel.swift:43-46 launches it on Linux. With Linux's default proc mount, other users can read process command lines. The recorded searches cover cached SSO secrets, which cannot detect this separate session credential. AWS identifies TokenValue as authenticating the managed-node connection and instructs callers never to share it. The pinned plugin already supports the environment-based handoff used by this repository's SSH paths. Sources: [AWS StartSession](https://docs.aws.amazon.com/systems-manager/latest/APIReference/API_StartSession.html), [Linux proc permissions](https://man7.org/linux/man-pages/man5/proc.5.html), [plugin 1.2.835.0 input handling](https://github.com/aws/session-manager-plugin/blob/1.2.835.0/src/sessionmanagerplugin/session/session.go#L155-L165). This conclusion follows from source inspection; no live AWS connection was run.
PROPOSAL: Specify a protected desktop-plugin credential handoff and require AC-19's proof to inspect child-process arguments using a seeded StartSession token. Cover desktop and tunnel-only launches as well as the existing SSH paths.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Integration and feasibility:440-441; Design / Behavior, identity and local state:646-651; Design / Windows and Linux parity with the macOS interface:797-798,829-834; Acceptance Criteria / AC-14, AC-27; Test Plan / AC-14, AC-27
EVIDENCE: The shell is single-instance per user session, while profile commands are serialized only within each helper. Windows SingleInstance.cs:26-27 uses session-local synchronization, but WindowsKeyValueStore.swift:8-16 selects one per-user settings.json. FileKeyValueStore.swift:12-22 reads that document once, and lines 43-54 rewrite its cached snapshot without checking for another writer. Two helpers permitted in different sessions can therefore overwrite each other's profile or settings changes. Atomic replacement prevents torn files but does not prevent this lost update. Neither Design nor the proof rows define cross-session ownership or conflict behavior.
PROPOSAL: Put the persistence ownership choice to the owner: enforce one writer per user across sessions, or reject conflicting writes against a checked revision. Add a two-helper scenario proving that one helper's settings save cannot silently remove a profile saved by the other.

### R-64

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / status and status_description; Acceptance Criteria / retained ticks, evidence and residuals; Review Log / latest acceptance
EVIDENCE: The document remains complete, with AC-31 ticked and the previous evidence and residuals retained. Its normative baseline now includes the settings-lock policy at Design:651-654 and the environment-based plugin handoff at Design:662-665, addressing omissions recorded in R-63. The latest acceptance still names R-55. The pinned feature-document standard requires resetting every criterion's tick, evidence and residual on a normative revision and obtaining acceptance for the changed baseline. Its next rules return none for complete, so this state bypasses the revised feature's acceptance and implementation route.
PROPOSAL: Resolve the revision's lifecycle state under the pinned standard before proceeding, using a new feature for any added scope. Reset the criterion state and obtain fresh acceptance for the changed baseline.

FINDING: F-02
KIND: factual
SEVERITY: blocking
WHERE: Scope / profile compatibility and OS adapters; Design / Behavior, identity and local state; Acceptance Criteria / AC-14, AC-19; Test Plan / AC-14, AC-19
EVIDENCE: The preserved portable-profile contract prohibits broadening access (portable-profiles.spec.md:106-108). AttachedFileWriter.swift:41-61 preserves Linux mode bits but replaces the original ACL with the temporary file's inherited ACL. An isolated native probe of that syscall sequence retained mode 0640 while replacing the ACL with the directory default. Under Linux's [ACL rules](https://man7.org/linux/man-pages/man5/acl.5.html), restoring the group mask can enable inherited named-user grants absent from the original file. On Windows, line 29 uses REPLACEFILE_IGNORE_MERGE_ERRORS; Microsoft's [ReplaceFileW contract](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-replacefilew) explicitly permits success without preserving ACLs under that flag. The proof rows do not require checking access throughout staging or after replacement. These conclusions concern the selected implementation and API contracts; no native Windows execution was observed.
PROPOSAL: Specify protected staging and fail-closed preservation of the original file's security metadata, or refusal when that cannot be guaranteed. Add native cases with a restricted file inside a more broadly accessible directory, checking temporary files and the final file.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / existing profile behavior; Design / Behavior, identity and local state; Acceptance Criteria / AC-14; Test Plan / AC-14
EVIDENCE: PortableProfileFiles.swift:15-18 reads through filesystem links and reports writability, but save at lines 21-29 never checks writability. AttachedFileWriter.swift:60-61 can replace a read-only Linux file when its directory is writable. The existing CFG-06 test explicitly requires read-only and symbolic-link refusal, but it tests macOS ProfileFileIO. The portable writer tests cover ordinary modes and content conflicts, not these refusal cases. AC-14's generic instruction to repeat native permission/rename cases can therefore pass while Windows/Linux omit preserved behavior.
PROPOSAL: Name native read-only, symbolic-link, hard-link and reparse-point refusal cases in AC-14's proof, using the actual helper profile-file adapter. Require unchanged destination bytes and no successful save when a case is refused.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Review Log / table rows R-62 and R-63
EVIDENCE: Blank lines at 1506 and 1508 separate R-62 and R-63 from the Review Log table. Markdown renders them as standalone paragraphs rather than rows under the table's column headings.
PROPOSAL: Remove the intervening blank lines so both records belong to the existing table.

### R-65

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 968df6f, scripts/check-boundaries.sh passed both shared targets. The archived source passed 131 portable Swift tests, and the freshly built Qt shell passed its command drive-throughs. The macOS and Windows native drive-throughs and built dependency graphs were not observed.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: not verified
EVIDENCE: The archived 968df6f source passed the portable helper connection tests, including multi-user agent forwarding and Viewer launch requests. Native authenticated desktop access, readiness failure/retry and agent rejection were not executed. The macOS single-user state-machine tests were not run.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: not verified
EVIDENCE: At 968df6f, portable helper web-forwarding and editor-command tests passed. No native run exercised the required concurrent capabilities against a target without DCV or from every supported client without Viewer.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: not met
EVIDENCE: The original 968df6f portable suite passed 131 tests. Additional isolated tests against its unchanged production adapter demonstrated successful saves to a read-only file, a symbolic link and a hard link, where refusal was expected. An actual AttachedFileWriter replacement also introduced an inherited ACL grant that allowed UID 65534 to read the saved file. See F-01 and F-02.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: not verified
EVIDENCE: The 968df6f portable suite passed its authentication-provider tests and helper test for rejected refresh followed by explicit sign-in and pending-connect completion. Native expiry/revocation, profile-change cancellation and preservation of established transport contexts were not observed across the matrix.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: not verified
EVIDENCE: At 968df6f, portable managed-browser and Linux unsupported-version refusal tests passed. Native browser consent, restore, ownership refusal and private-domain behavior after transport loss were not executed. The macOS browser tests were not run.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: not verified
EVIDENCE: The 968df6f portable editor-proxy, lease-owner and helper editor tests passed. Source inspection found accept-new host checking with a dedicated known-hosts file in RemoteSSH.swift. Native concurrent windows, dirty buffers, helper interruption, replacement and recovery through the original workspace were not observed.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: not verified
EVIDENCE: At 968df6f, portable cancellation, helper shutdown and wake tests passed, as did Qt helper-host and resume tests. Seven systemd containment cases skipped because no user systemd instance was reachable. Native crash, sleep, logoff and macOS normal-Quit cleanup were not observed.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: not verified
EVIDENCE: At 968df6f, the portable suite passed the synthetic session-token environment-handoff test and Linux private-file tests. Source inspection confirmed the desktop plugin arguments contain the environment variable name instead of TokenValue. The complete native seeded-secret, cross-user access and substitution matrix was not executed.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: not verified
EVIDENCE: At 968df6f, the portable Swift and AWS-client suites passed. This Linux review did not execute the full macOS package suite, build the macOS release artifact or exercise its native interaction and recovery flows.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: not verified
EVIDENCE: At 968df6f, packaging and workflow source were inspected, and release-script tests passed their package-version cases. No MSI, RPM or DEB installation, running-client upgrade, removal, partial replacement or failed-upgrade recovery scenario was executed.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: not verified
EVIDENCE: At 968df6f, 131 portable Swift tests and freshly built Qt shell tests passed. No real SSO, AWS, SSM/plugin traffic or installed native-integration scenario was executed. Historical evidence in the document was not treated as an observed result.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: not verified
EVIDENCE: At 968df6f, scripts/release/test-release-assets.sh passed its simulated independent-upload, immutable-asset and latest-release cases. Final platform packages were not rebuilt or unpacked, and actual publication, failure recovery, Homebrew installation and WinGet checksum verification were not observed.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: At 968df6f, portable tests passed for replaced-plugin refusal before authorization and Linux unsupported-browser refusal. The full missing-capability matrix and native audited outbound-network checks, including their positive control, were not executed.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: not verified
EVIDENCE: At 968df6f, persistence and recovery source was inspected. The prescribed macOS backup, upgrade, state-writing, rollback and byte/decoded-content comparisons were not executed on this Linux host.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: not verified
EVIDENCE: At 968df6f, portable protocol tests and 13 Qt HelperHostTest cases passed, covering handshake, terminal results, cancellation and restart behavior. Seven native systemd containment cases skipped. Windows containment and native shell/helper termination during real transports were not observed.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: not verified
EVIDENCE: The archived 968df6f AWS client passed 34 tests in eight suites on Swift 6.4.2, including signing, endpoint, request, retry, quota and clock-skew checks. The main package passed its client-service tests. Native AWS operations across the matrix and inspection of every shipped artifact were not observed.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 968df6f, the scanner reported 107 inventoried controls. Portable helper parity tests, 16 Qt ShellTest cases and seven Qt ParityTest cases passed. Windows drive-throughs and the required native control pass on each declared desktop were not executed.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: At 968df6f, portable helper tests passed for the 120-second default, non-delayed connection, expiry, shutdown cleanup, stale-file sweep, overlapping connects and clock movement. Native cold-Viewer launch and the unchanged macOS launcher/message tests were not observed.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: not verified
EVIDENCE: At 968df6f, scripts/release/test-release-assets.sh passed all release and CI-graph checks, including its negative mutations. ci.yml calls the pinned version-workflow without configuration inputs. Actual unlabelled, labelled and already-tagged runs at this commit were not observed, so the composite criterion is not established.

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: SSMConnectKit/Sources/SSMConnectHelperCore/AttachedFileWriter.swift:20-29,41-61; Scope / profile compatibility and OS adapters; Design / Behavior, identity and local state; Acceptance Criteria / AC-14; Test Plan / AC-14
EVIDENCE: An isolated test invoked the unchanged 968df6f AttachedFileWriter on a mode-0640 file without a named-user grant, inside a directory whose default ACL granted UID 65534 read access. Replacement succeeded, retained mode 0640 and introduced that named-user grant. A separate container running as UID 65534 then read the synthetic profile contents successfully. The Linux writer copies mode bits but retains the temporary file's inherited ACL. The Windows branch writes its temporary file before protecting it and passes REPLACEFILE_IGNORE_MERGE_ERRORS; Microsoft's [ReplaceFileW contract](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-replacefilew) permits success without preserving ACLs under that flag. Windows execution was not observed. This violates the preserved profile contract's prohibition on broadening access.
PROPOSAL: Protect staged contents and preserve the destination's security metadata, refusing the save when preservation cannot be guaranteed. Add native tests that check another user's access during staging and after replacement.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: SSMConnectKit/Sources/SSMConnectHelperCore/PortableProfileFiles.swift:15-29,37-42; SSMConnectKit/Sources/SSMConnectHelperCore/AttachedFileWriter.swift:41-61; Acceptance Criteria / AC-14; Test Plan / AC-14
EVIDENCE: Additional tests in a scratch archive of 968df6f exercised the actual PortableProfileFiles adapter with read-only, symbolic-link and hard-link destinations. All three saves succeeded; each refusal assertion failed. The read-only snapshot reported isWritable=false, but save never checks it. Neither the adapter nor its replacement writer rejects linked destinations. The preserved portable-profile contract requires read-only handling and link refusal at portable-profiles.spec.md:48,179-182,231-234.
PROPOSAL: Enforce destination writability and no-follow regular-file checks, including hard-link and Windows reparse-point refusal, in the production adapter. Add tests requiring refusal with unchanged destination bytes and link relationships.

FINDING: F-03
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / status and status_description; Design / Behavior, identity and local state; Acceptance Criteria / retained ticks, evidence and residuals; Test Plan / AC-14, AC-16 and AC-19; Review Log / latest acceptance
EVIDENCE: At 968df6f the document remains complete, but git diff 6000fc2 HEAD shows normative changes to browser support, settings-write conflict handling, plugin credential handoff, proof rows and covers since the latest acceptance, which still names R-55 at 6000fc2. AC-31 remains ticked and the previous evidence and residuals remain. The pinned standard requires resetting criterion state and obtaining acceptance for a revised baseline. Observed vh-adlc gate complete failed accepted and spec_review_clean, among other conditions, while vh-adlc next returned action none because status is complete.
PROPOSAL: Reconcile the changed baseline through the pinned acceptance workflow before claiming completion, resetting criterion state for the normative revision. Use a new feature for scope added after completion.

### R-66

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At the target, scripts/check-boundaries.sh passed both shared targets. Package and shell composition inspection found the shared Swift workflows. Linux package tests and Qt drive-throughs passed. The required native UI drive-through across every supported client was not observed.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: not verified
EVIDENCE: Exact-target CI run 47467944660 passed the macOS package suite, including connection state-machine tests. Native DCV authentication, readiness failure/retry and agent rejection on the supported targets were not observed.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: not verified
EVIDENCE: At the target, shared helper tests and the macOS connection tests passed their simulated independent-action cases. No native run against a desktop-free target, with Viewer absent and concurrent capabilities, was observed.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: not verified
EVIDENCE: At the target, Linux attached-file tests passed ACL preservation, protected staging, outside-write conflicts, symbolic-link refusal and mode preservation. Exact-target macOS CI passed CFG-03, CFG-04, CFG-07 and persisted-state compatibility tests. Windows portable tests passed. The complete native permission, replacement-failure and migration checks were not observed.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: not verified
EVIDENCE: At the target, ClientAuthProviderTests and helper authorization tests passed on Linux and in Windows CI, including rejected-refresh recovery and pending-action resume with fake services. Native expiry/revocation, cancellation and established-connection context checks were not observed.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: not verified
EVIDENCE: At the target, browser discovery/preflight and helper browser tests passed; the macOS package suite passed. Source inspection confirmed platform-specific browser selection and managed-profile routing. Native browser consent, restore, ownership refusal and transport-loss routing checks were not observed.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: not verified
EVIDENCE: At the target, workflow lease/proxy tests and helper editor-recovery tests passed. No native VS Code scenario covering unsaved content, helper loss, replacement recovery and retained host-key checks was observed.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: not met
EVIDENCE: At the target, the repository's scope_probe returned the inherited session scope unchanged. A probe linked against the target's Linux containment implementation reported empty_callback=true owned_process_alive=true when systemctl failed, including after connection deletion. These contradict cleanup guarantees in the failure paths described in F-01 and F-02. Native systemd crash and sleep scenarios were not executed because the user bus was unavailable.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: not verified
EVIDENCE: At the target, portable file, cache, lease and plugin-handoff tests passed. Inspection confirmed StartSession responses are passed through the plugin environment rather than command-line arguments. The required native synthetic-secret searches, cross-user access and substitution checks were not observed in full.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: not verified
EVIDENCE: Exact-target CI run 47467944660 passed 398 macOS package tests in 48 suites. Its live client, browser and editor scenarios were skipped. Native behavioral comparison with the baseline and a completed release-artifact validation were not observed.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: not verified
EVIDENCE: At the target, packaging inspection confirmed the Windows late-removal schedule and Linux packaging paths. Final-package installation, active-connection upgrade/removal, partial replacement and failed-install recovery across the declared matrix were not observed.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: not verified
EVIDENCE: At the target, Linux Swift and Qt tests passed, and Windows portable Swift tests passed in CI. These use controlled services or shell fakes. Real SSO, SSM traffic and final native-integration scenarios were not observed.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: not verified
EVIDENCE: At the target, release-script tests passed independent uploads, immutable asset reuse and latest-release selection. Packaging sources include helper/runtime and notice handling. Completion and inspection of every final artifact, native installs and the required publication-retry scenarios were not observed.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: At the target, macOS capability-preflight tests, Linux browser-preflight tests and helper refusal tests passed. The Linux browser test exercised the real discovery adapter. Native capability-removal checks with operating-system network logging and the specified positive controls were not observed across the matrix.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: not verified
EVIDENCE: Exact-target macOS CI passed the persisted-state compatibility suite. The native upgrade, rollback, restored-file comparisons and post-rollback consent/conflict/restore procedures were not observed.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: not met
EVIDENCE: At the target, protocol tests and Qt helper-host tests passed their fake-service cases. The scope probe confirmed reuse of an inherited session scope, and the containment failure probe confirmed an empty callback while an owned process survived. F-01 and F-02 invalidate the helper-lifetime guarantee. Native socket inventory and StartSession-count scenarios were not observed.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: not verified
EVIDENCE: At the target, the AWS client package passed 34 tests locally on Linux and in macOS and Windows CI. These cover signing, endpoints, requests, errors, retries, clock skew and retry quota. Production package manifests exclude the SDK and CRT. Required native AWS requests and inspection of every final shipped artifact were not observed.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At the target, check-macos-parity.mjs reported 107 controls, all inventoried. Qt parity tests passed command, confirmation, availability and cancellation checks; shared helper parity tests passed. Complete Windows shell drive-throughs and the required native control exercises on the declared desktops were not observed.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: At the target, helper tests passed the 120-second default, nonblocking connect, delayed deletion, quit cleanup, orphan sweep, overlapping connects and clock-change cases. Platform message tests and macOS launcher tests passed. The native Ubuntu cold-Viewer desktop-opening scenario was not observed.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: not verified
EVIDENCE: At the target, release-script and graph mutation tests passed. Inspection verified the version-workflow pin, its bundled-configuration default and the v0.1.3 tag's resolution to c30d3b5bf3e902a0043f6eb916f968f06378e38c. Exact-target CI run 47467944660 passed every check before tagging v0.8.2-feat-shared-swift-core.3. The required unlabelled and repeated-same-head runs were not observed.

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: linux/src/systemd_containment.cpp:81-95,101-118; linux/src/main.cpp:34-37; Context / Owner summary; Design / Integration and feasibility; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27
EVIDENCE: At the target, running the repository's scope_probe ensure-scope returned "session-544.scope session-544.scope". ensureOwnScope accepts every existing .scope without establishing that its lifetime belongs to this shell. The helper is then bound to that inherited unit. When launched from a terminal or login scope that remains populated after the shell dies, that scope does not stop; a SIGSTOPped helper cannot process pipe EOF, and the parent-death signal kills only the systemd-run wrapper. The helper and its transports therefore lack the promised crash cleanup in this launch path. The full native crash scenario could not run because the user bus was unavailable.
PROPOSAL: Establish a lifecycle boundary owned by this shell even when it inherits a populated scope. Add a native test that launches from a surviving terminal/session scope, suspends the helper, kills only the shell and verifies all owned transport processes end within 10 seconds.

FINDING: F-02
KIND: factual
SEVERITY: blocking
WHERE: linux/src/systemd_containment.cpp:20-25,122-144; linux/src/helper_host.cpp:205-216; Context / Owner summary; Design / Integration and feasibility; Acceptance Criteria / AC-18, AC-27; Test Plan / AC-18, AC-27
EVIDENCE: A credential-free probe linked against the target's compiled containment implementation supplied failing systemctl commands and a simulated manager-owned child. It printed "empty_callback=true owned_process_alive=true" 200 milliseconds after connection deletion. The run helper converts command failure into empty output, and terminateAndWaitEmpty treats that empty output as proof the unit is gone. HelperHost uses this callback to complete shutdown or launch a replacement, so a failed stop/query can leave old transports alive while cleanup is reported complete. Probe sources and output are under /tmp/ssm-review-containment-7ffb1f0.vPW2CC.
PROPOSAL: Preserve command success separately from output and refuse to confirm cleanup or launch a replacement while unit state is unknown. Add regression cases for failed and timed-out stop/query commands that require positive evidence of an empty unit before continuing.



### R-67

CRITERION: AC-11 Each supported desktop client performs its connection workflows through the same shared Swift core, without a second language implementation of those rules.
VERDICT: not verified
EVIDENCE: At 54049c2, scripts/check-boundaries.sh passed, the Linux Swift package passed 134 tests, and Qt shell and parity tests passed. Source inspection confirms the shared targets and helper composition. macOS and Windows runtime execution was not observed.

CRITERION: AC-12 Single-user and multi-user desktop connections retain the current authentication, readiness, viewer-launch and no-shared-user-fallback behavior on each supported DCV target.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux helper tests passed with injected desktop services. Native desktop authentication, readiness failures, Viewer access and rejection behavior across the supported targets were not executed.

CRITERION: AC-13 Tunnel-only, web and editor actions operate independently without unintended DCV password fetch, desktop provisioning or Viewer launch, including against a target with no DCV server or desktop environment and on a client without DCV Viewer.
VERDICT: not verified
EVIDENCE: At 54049c2, the portable helper and editor tests passed. No native headless-target scenario or concurrent native capability scenario was executed.

CRITERION: AC-14 Existing profiles remain readable and retain identity, portable fields, checked attached-file saves, conflict recovery and explicit consent across the migration.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux tests passed for attached-file consent, conflicts, permissions, ACL preservation, links, stale settings and failed writes. Windows ACL and replacement execution, macOS compatibility tests and native migration scenarios were not observed.

CRITERION: AC-15 One shared authorization workflow preserves silent refresh, explicit sign-in recovery, pending-action context and cancellation without redirecting established connections.
VERDICT: not verified
EVIDENCE: At 54049c2, ClientAuthProviderTests and helper authorization tests passed on Linux, including refresh rejection and explicit sign-in recovery. Native expiry, cancellation and established-connection preservation scenarios were not executed.

CRITERION: AC-16 Supported browser integrations retain consent, ownership, restore and fail-closed private-domain routing without modifying unrelated browser or system settings.
VERDICT: not verified
EVIDENCE: At 54049c2, portable managed-browser and unsupported-browser tests passed. Source inspection confirmed the generated PAC routing. Real browser consent, policy refusal, ownership, restore and transport-loss behavior across the matrix were not executed.

CRITERION: AC-17 Native editor access preserves stable workspace authority, owned leases, unsaved windows and explicit replacement/recovery behavior without weakening host trust.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux lease-owner, editor-proxy and helper editor tests passed. Native VS Code windows, dirty buffers, host-key enforcement and recovery through a replacement helper were not exercised.

CRITERION: AC-18 Disconnect, cancellation, app exit, crash and supported sleep/logoff transitions leave no unintended owned local processes or reusable unauthorized access; on macOS, the plugin and ssh processes and the temporary SSH key folder that a force-quit or crash of the app leaves behind are outside this feature (#39).
VERDICT: not verified
EVIDENCE: At 54049c2, portable teardown and wake tests passed, and Linux HelperHostTest reported 16 passed. Seven native systemd containment tests skipped because the user manager was unreachable; the Qt resume test also skipped. Native Windows and macOS lifecycle scenarios were not observed.

CRITERION: AC-19 Profiles, ordinary state/events, diagnostics and temporary artifacts do not expose credentials or tokens; local caches and integration artifacts enforce the target OS's ownership and permission rules.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux permission tests and the synthetic environment-only plugin-session test passed. Native cross-user denial, comprehensive secret searches, Windows ACL enforcement and macOS artifact inspection were not executed.

CRITERION: AC-20 The macOS application retains its current native interaction and documented desktop, browser, editor and recovery behavior while using the extracted core, except that AWS retry settings and configured AWS endpoints no longer affect it, its STS identity request uses the correct China endpoint, and an action missing a hard requirement is refused before any AWS call.
VERDICT: not verified
EVIDENCE: At 54049c2, portable package and AWS client tests passed on Linux. The macOS package suite, release build and native preservation scenarios were not executed.

CRITERION: AC-21 Every declared Windows/Linux artifact installs, starts with its required dependencies, upgrades and uninstalls correctly on its declared native OS/CPU/desktop matrix, including while a prior version is running, without interrupting it unless the user agrees.
VERDICT: not met
EVIDENCE: At 54049c2, an isolated probe linked to the exact Linux launcher started a synthetic helper already marked as another build, producing REPLACED_HELPER_LAUNCHED=1 status=Updated. Rejection happened after launch, contradicting the accepted upgrade rule and replacement-launch proof. See F-02. Native installer scenarios were not executed.

CRITERION: AC-23 Supported Windows and Linux clients complete real SSO/refresh, AWS/SSM/plugin and native-integration scenarios; cross-compilation is not their sole support evidence.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux portable and Qt tests ran with synthetic services. No real SSO, AWS, Session Manager traffic or native integration acceptance was executed.

CRITERION: AC-24 macOS, Windows and Linux artifacts remain independently buildable and releasable, with all selected core/helper assets and required notices present in their final packages.
VERDICT: not verified
EVIDENCE: At 54049c2, scripts/release/test-release-assets.sh passed against its fake GitHub service, and Linux Swift and Qt sources built. Final platform packages, their contents, native installs and concurrent publication were not observed.

CRITERION: AC-25 An action whose required capability is unavailable on the platform is refused with a message naming that capability, before any AWS call, process launch or configuration write, and without switching to another connection mode; the one process allowed first is the Linux browser discovery's `--version` probe.
VERDICT: not verified
EVIDENCE: At 54049c2, portable helper preflight tests passed, including unsupported Linux Chrome refusal after only its version probe. The macOS capability suite and native operating-system network, process and configuration audits were not executed.

CRITERION: AC-26 Upgrading macOS from the current release to the refactored app, and reinstalling the current release afterwards, keeps profiles, attachments, editor recovery intent and integration metadata usable, with identity, consent and restore behavior unchanged.
VERDICT: not verified
EVIDENCE: At 54049c2, compatibility test sources and persisted-state writers were inspected. Neither the macOS compatibility suite nor the native upgrade, rollback and backup-restoration procedure was executed.

CRITERION: AC-27 On Windows and Linux, each shell's helper is reachable only through its own pipes and ends with its shell; every admitted command receives exactly one terminal result; and no command is ever repeated after a helper stop.
VERDICT: not met
EVIDENCE: At 54049c2, portable protocol tests and 16 Linux host tests passed. An isolated .NET probe linked directly to Windows HelperHost.cs reproduced AFTER_RETRY helpers=2 cleanupPending=True status=Ready. Manual Retry bypasses cleanup-before-replacement. A separate startup-failure probe also exposed an uncaught exception. See F-01 and F-03. Native containment remains unverified.

CRITERION: AC-28 Every client reaches AWS through the one SSM Connect AWS client, no shipped artifact contains aws-sdk-swift or aws-crt-swift, and each SDK operation the app uses sends the same requests, retries the same failures, corrects a skewed clock the same way and yields the same user-facing errors as the current SDK-based app with no retry settings configured; the STS identity request sends the same request as today's direct path, except that in China regions it goes to the resolver's `amazonaws.com.cn` host, and keeps its single attempt.
VERDICT: not verified
EVIDENCE: At 54049c2, swift test for SSMConnectKit/AWSClient passed 34 tests in eight suites on Linux, covering signing, requests, errors, endpoints, retries, clock skew and quotas. Source manifests use the shared client. Windows/macOS execution, native AWS requests and final shipped-artifact inspection were not observed.

CRITERION: AC-29 On Windows and Linux, every user action and setting of the macOS menu, settings window and profile editor is offered by the shell, runs the shared workflow through a helper command (the Zen-only controls refusing naming the browser capability until #38), and keeps macOS's confirmations and availability rules; controls that interrupt work in progress cancel the running command of their workflow; and the parity inventory lists none as missing.
VERDICT: not verified
EVIDENCE: At 54049c2, check-macos-parity.mjs reported 107 controls in the inventory; Swift command-table tests passed; Qt ParityTest reported seven passed, including confirmations, availability and cancellation races. Windows WPF tests and the required native control scenarios were not executed.

CRITERION: AC-30 On Windows and Linux the DCV connection file stays readable for 120 seconds after the Viewer is asked to open it, without delaying Connected, and is removed at the end of that window, at Quit, or after a crash by the sweep of a later connect once its window has passed; a Viewer that takes up to that long to start opens the desktop; the missing-Viewer message names the platform's own install; and macOS keeps its current window and message.
VERDICT: not verified
EVIDENCE: At 54049c2, Linux helper tests passed for the default window, asynchronous connection completion, delayed deletion, quit cleanup, orphan sweep, overlapping connects and clock changes. Native cold Viewer acceptance and macOS launcher/message execution were not observed.

CRITERION: AC-31 Each release version is calculated and tagged once, after every check job of its run has passed, by `vhco-pro/version-workflow` with the GitVersion configuration bundled with its tag action; only `main` and a branch whose open PR has the `release:preview` label at that commit are tagged; and a release publishes only the tag its own run pushed. The publishing jobs are the release, macOS, latest-mark, Windows, WinGet submission and Linux jobs; every other job except the version job is a check job.
VERDICT: not verified
EVIDENCE: At 54049c2, scripts/release/test-release-assets.sh passed every release and graph regression. Source inspection confirmed the pinned version-workflow call, check dependencies, tagged gates and absent gitversion.yml. Actual labelled/unlabelled branch runs, tag creation and same-head reruns were not observed.

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Design, Integration and feasibility; AC-27; Test Plan AC-27; windows/src/SSMConnect.App/Helper/HelperHost.cs:127-134,315-340; windows/src/SSMConnect.App/Shell/TrayMenu.cs:38-49
EVIDENCE: StopAsync sets Starting before awaiting cleanup. RetryAsync allows Starting and immediately launches another helper. Retry Core stays enabled in the tray. A .NET 10.0.404 probe linked directly to the reviewed HelperHost.cs held TerminateAndWaitEmptyAsync pending, pressed Retry and observed AFTER_RETRY helpers=2 cleanupPending=True status=Ready. This violates the requirement to empty the old container before replacement.
PROPOSAL: Serialize launch, retry and cleanup, refusing Retry while a helper is starting or its container is being emptied. Add a Windows host regression that holds cleanup pending and verifies that repeated Retry requests start no helper.

FINDING: F-02
KIND: factual
SEVERITY: blocking
WHERE: Design, Migration, performance and release boundaries, lines 981-996; AC-21; Test Plan AC-21; linux/src/systemd_containment.cpp:176-195; linux/src/helper_host.cpp:74-89
EVIDENCE: The accepted rule requires checking the helper file before launch and refusing a replacement belonging to another build. SystemdHelperSpawner starts the path without inspecting its build marker. An isolated probe linked to the reviewed Linux host library used fake systemd tools and a synthetic helper marked new-build against an old-build shell. It observed REPLACED_HELPER_LAUNCHED=1 status=Updated: the replacement executable ran before its handshake refused the shell. This was an existing mismatch, not the stated check-to-start exception.
PROPOSAL: Check the helper's recorded build before starting its service and distinguish replaced, unreadable and removed files. Retain the handshake for a file swapped after that check, and add regressions asserting that an already mismatched helper never executes.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Design, Integration and feasibility; Test Plan AC-27; windows/src/SSMConnect.App/Helper/HelperHost.cs:180-190; windows/src/SSMConnect.App/Helper/JobHelperSpawner.cs:28-42; windows/src/SSMConnect.App/App.xaml.cs:25-57
EVIDENCE: LaunchAsync does not catch spawner startup failures. A probe linked to the exact source supplied a spawner throwing the Win32Exception that Process.Start can raise and observed START_FAILURE escaped=Win32Exception status=Starting message=<null>. The WPF async-void OnStartup awaits StartAsync without handling that exception, so a missing or blocked helper bypasses the promised unavailable message and Retry state.
PROPOSAL: Handle helper startup failures, release partially acquired process/job resources and enter Unavailable with the stated Retry behavior. Add a regression for a spawner that throws before returning a connection.



## Sources

- Owner direction on 2026-11-12: preserve working Swift, share its core across
  macOS/Windows/Linux, permit component redesign, adopt vh-adlc and prepare a
  clean consolidation branch before implementation.
- Owner decisions on 2026-11-17 in session: a bundled helper (Q1); the
  matrix of Windows 11 x64, Fedora 43 x86-64 KDE Plasma 6 and Ubuntu 24.04 LTS
  x86-64 (Q2); a Qt 6 Linux shell (Q3); baseline-relative budgets of 1.10 and 1.5
  times (Q4); an upstream SDK/CRT fix first (Q5); no automatic replay (Q6); an
  unsigned per-user MSI through WinGet, `.rpm` and `.deb` on the GitHub Release,
  with SignPath signing and pkg.vhco.pro repositories as later features (Q7);
  a private child helper per shell over pipes (Q8); app-process measurement by
  median of ten runs (Q9); the macOS browser matrix on every platform (Q10);
  refusal only without a hard requirement, with the DCV desktop optional and
  editor, web forwards and tunnels primary on targets without a GUI (Q11);
  orphaned SSM sessions left to the idle timeout (Q12); a transient systemd user
  service on Linux (Q13); one automatic restart, then a visible error (Q14); fixed
  named comparison hosts (Q15); clock-skew correction matching the SDK, after
  the T5 live run exposed the gap (owner decision 2026-11-21); after T3 found no Windows support upstream, one
  SSM Connect AWS client on every platform, macOS switched last (replacing Q5);
  a fixed SDK-default retry policy (Q21); the STS identity request moved into
  the client (Q22); configured endpoints ignored too, with both differences
  recorded as exceptions in `AGENTS.md` and AC-20 (Q23); the STS request kept at
  one attempt (Q24); today's editor proxy cleanup kept (Q25); one release created
  before platform jobs that attach their own assets (Q26); STS on the client's
  resolver with the China correction as a third exception (Q27); published
  assets never change (Q28); a running Linux client keeps its connections but
  refuses new actions after an upgrade or removal (Q29); the editor proxy refuses
  new channels the same way (Q30); launches check the exact executable's build
  (Q31); uninstall keeps user data (Q32); only the macOS job marks a release
  latest (Q33); the Linux rule narrowed to never launching a mixed build (Q34);
  the latest step serialized in a queued concurrency group (Q35); the
  check-to-start race accepted where the handshake and proxy self-check catch it
  (Q36); the preflight applied on macOS as a fourth exception (Q37); the same failure rules for every helper with
  Cancel bounding a stall (Q16); helper-owned editor leases (Q17); asking before
  closing on Windows and running until quit on Linux during installs (Q18); the
Linux helper unit bound to the shell's systemd scope (Q19); a failed Linux
install repaired by reinstalling with dnf or apt (Q20).
- [Current main baseline](https://github.com/vhco-pro/ssm-connect/commit/eb4f0bc0b8f98f206ed519feb461c70ba3614b41):
  application source and release behavior retained by this branch.
- `git show 2aa079d:docs/specs/cross-platform-client.spec.md`: the original
  two-core decision explicitly rejected Swift/.NET FFI for integration cost,
  not a demonstrated inability to run a refactored Swift core on Windows.
- `git show ce24cf2:SSMConnectKit/Package.swift`: the historical Swift target
  split; current macOS features still need to be retained during extraction.
- `git rev-parse ce24cf2^{tree}` returned
  `116eb74004527f7fe741dbadd93077e1091113fe`; the preservation commit matched
  the staged source tree, including all 18 previously untracked files.
- `git diff --exit-code 0a38c0e^1 0a38c0e -- .` passed: the archival merge
  changed no active source files.
- [Swift platform support](https://www.swift.org/platform-support/): Swift
  development/deployment support includes Windows and Linux.
- [AWS SDK for Swift setup](https://docs.aws.amazon.com/sdk-for-swift/latest/developer-guide/setting-up.html):
  SDK cross-platform/toolchain guidance; not native validation of this app.
- [Pinned aws-crt-swift manifest](https://github.com/awslabs/aws-crt-swift/blob/d1678252cb3da2d34f70db43e402927360df4d8c/Package.swift):
  its Windows `aws-c-io` exclusions omit `source/bsd`, consistent with the native
  backend's observed attempt to compile the BSD kqueue source on Windows.
- [Feature-document conventions](https://github.com/vhco-pro/docs/blob/0c983f6793bfe35eb96ae95ad0c361c6200af44f/conventions/feature-documents.md)
  and [prose guide](https://github.com/vhco-pro/docs/blob/0c983f6793bfe35eb96ae95ad0c361c6200af44f/guides/humanize-prose.md):
  the pinned format and authoring rules for this revision.
- [Fix problems that block programs from being installed or removed](https://support.microsoft.com/en-us/topic/fix-problems-that-block-programs-from-being-installed-or-removed-cca7d1b6-65a9-3d98-426b-e9f927e1eb4d),
  read 2026-11-24: Microsoft's Program Install and Uninstall troubleshooter fixes
  "corrupted registry keys or incomplete uninstall data" that prevent installing or
  removing programs; the page offers its download under Windows 10 and different
  guidance for Windows 11. It was considered as the recovery for a stale entry and
  not adopted, since no run exercised it (review R-37).
- Owner question and decisions on 2026-11-24: why the release stopped using the
  shared tag action; follow the delivery standard with the recommended same-workflow
  design; add AC-31; keep the shared example's concurrency; ship this design and
  rework building artifacts once before the tag later (#43); run no feasibility
  spike in CI; run the full macOS package suite before the tag and delete the
  spike folders (review R-51).
- Owner decision on 2026-11-25 (review R-58): the CI graph check guards the job
  graph, gates and permissions; test command contents are guarded by code review,
  not pinned (T93).
- [Delivery conventions](https://github.com/vhco-pro/docs/blob/0c983f6793bfe35eb96ae95ad0c361c6200af44f/conventions/delivery.md) and
  [shared delivery](https://github.com/vhco-pro/docs/blob/0c983f6793bfe35eb96ae95ad0c361c6200af44f/knowledge/shared-delivery.md): the bundled GitVersion
  configuration, one component deciding the version, `version-workflow` tagging after
  checks. Delivery conventions
  recover a failed release with a fresh dispatch, which does not apply here (see
  Design).
- [Tag-driven Go releases](https://github.com/vhco-pro/docs/blob/0c983f6793bfe35eb96ae95ad0c361c6200af44f/knowledge/tag-driven-go-releases.md): checks before
  the tag protect the version number; a re-run fixes a transient failure, not a
  deterministic one; the same-workflow arrangement without an App, whose
  `GITHUB_TOKEN` tag push starts no workflow so a dependent job publishes, and in
  which a failed release is retried with Re-run failed jobs.
- [vhco-pro/version-workflow v0.1.2](https://github.com/vhco-pro/version-workflow/blob/46a1ac93fdbd3abaa3a7d17259c5565edd2053c0/.github/workflows/version.yml):
  its inputs and outputs, the preview-label gate, tagging only when the tag is new,
  and that it declares no permissions.
- [vhco-pro/version-workflow v0.1.3](https://github.com/vhco-pro/version-workflow/releases/tag/v0.1.3)
  ([PR #6](https://github.com/vhco-pro/version-workflow/pull/6)) and
  [michielvha/gitversion-tag-action v7.0.5](https://github.com/michielvha/gitversion-tag-action/releases/tag/v7.0.5)
  ([PR #14](https://github.com/michielvha/gitversion-tag-action/pull/14)): the bundled
  configuration keeps a tagged branch head's prerelease version, so a second run at
  an already tagged labelled head tags nothing (T89).
- [go-release-workflow same-workflow example](https://github.com/vhco-pro/go-release-workflow/tree/311467ed4ba150944298460af16497abad8b7a69/examples/same-workflow):
  the `ci.yml` and `preview.yml` this design follows, its concurrency and its
  rerun note.
- [CodeQL run 45459504042](https://github.com/vhco-pro/ssm-connect/actions/runs/45459504042)
  (PR #41, head b1c433f): the full macOS package suite failed on a hosted macOS
  runner in `stopWhileStartingEndsSSH` (WebForwardsStateMachineTests.swift:477),
  with no tunnel handle recorded (T87).
