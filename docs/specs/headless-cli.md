---
status: draft
status_description: "Independent review found a blocker; decisions and revision pending."
issue: null
goal: "Open an authenticated workstation shell or run a command from a headless macOS, Windows or Linux client."
covers:
  - linux/
  - windows/
  - SSMConnectKit/Package.swift
  - SSMConnectKit/Sources/SSMConnectDomain/
  - SSMConnectKit/Sources/SSMConnectWorkflow/
  - SSMConnectKit/Sources/SSMConnectAWS/
  - SSMConnectKit/Sources/SSMConnectMacOS/
  - SSMConnectKit/Sources/SSMConnectWindows/
  - SSMConnectKit/Sources/SSMConnectLinux/
  - SSMConnectKit/Sources/SSMConnectProxy/
  - SSMConnectKit/Sources/SSMConnectHelperCore/
  - SSMConnectKit/Tests/
  - packaging/
  - project.yml
  - .github/workflows/
  - README.md
---

# Plan: Headless workstation CLI

Provide a terminal entrypoint for a user or agent to reach a configured workstation through SSM
without a graphical session or VS Code.

## Context

### Owner summary

A server without a GUI cannot use the existing menu to prepare the SSH lease. A user or agent needs
both an interactive shell and a way to run a command without starting a desktop. The proposed
cross-platform CLI reads an existing local profile or a portable profile file, uses the user's AWS SSO
session, and opens an SSH channel to the profile's mapped workstation user.

The owner chose Swift, standalone packages for macOS, Windows and Linux, and a foreground process
for each connection. The CLI needs a new non-editor preparation path and platform-specific
process and packaging work. It refuses an expired login, an unexpected replacement or a changed
host key with an actionable error. An external login workflow can refresh
SSO; the CLI then retries only when invoked again. A stopped workstation is not started. The CLI
keeps OpenSSH's exit-status behavior, including the ambiguity of exit code 255.

Existing GUI, editor, desktop and browser flows stay unchanged. The CLI must not require VS Code
or DCV and must not copy credentials from another machine. It uses a private temporary key and
the current account's identity rather than a shared fallback user.

The proposed checks cover real shell and command execution, session cleanup, authorization,
concurrent use and replacement refusal on each supported platform without a display. They are
planned, not observed. Swift is not installed on the current tooling server; a source inspection
does not prove a new CLI will build or work on any platform. The first independent spec review found a blocker and design gaps. The decisions below and a new
review are needed before acceptance, which would authorize task planning, not implementation,
release or live workstation access.

### Background

The affected user has a central Linux tooling server with no GUI. Without a prepared lease, the
managed SSH alias fails, so access requires a separate GUI recovery step after authentication.
The simplest alternative is to sign in and prepare editor access from a GUI-equipped client.
That does not solve access from this server. A foreground CLI removes the GUI dependency without
requiring a permanent service.

The Linux entrypoint starts `QApplication` and the tray-owned helper (`linux/src/main.cpp:25-38`).
The README's headless desktop setting disables Viewer launch, but still describes a profile and
menu-based connection (`README.md:106-120`). Editor recovery is a menu operation
(`README.md:170-175`). The proxy requires a live, same-build, unexpired lease before AWS calls and
refreshes the EC2 Instance Connect key for each channel
(`SSMConnectKit/Sources/SSMConnectWorkflow/EditorProxy.swift:4-8,42-65`).
The helper already exposes editor recovery as an internal command
(`SSMConnectKit/Sources/SSMConnectHelperCore/HelperRuntime.swift:191-195`).

The package already builds Swift helper and proxy products and shares the domain, workflow and
AWS client layers across platforms (`SSMConnectKit/Package.swift:10-16,50-80`).
The editor preparation path requires an installed editor and editor setup
(`SSMConnectKit/Sources/SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:260-271`).
The private helper provides no commands on macOS (`SSMConnectKit/Sources/SSMConnectHelper/main.swift:30-38`).
Its Windows and Linux lease owner is process-based, while macOS checks an application bundle
(`SSMConnectKit/Sources/SSMConnectWorkflow/LeaseOwner.swift:39-60`;
`SSMConnectKit/Sources/SSMConnectMacOS/RemoteSSHBridge.swift:10-22`).
The existing Fedora desktop package requires Qt and systemd (`packaging/linux/ssm-connect.spec:22-27`).
Its build uses a static Swift runtime but still links system libcurl and builds separately for
Fedora and Ubuntu (`packaging/linux/build-packages.sh:57-76`). Windows packages the Swift runtime
DLLs (`packaging/windows/Build-Release.ps1:114-161`); macOS signs embedded helpers
(`project.yml:61-107`). These are existing release paths, not proof of a CLI package.

## Scope

Provide terminal access on macOS, Windows and Linux using existing workstation profile data.
The initial supported platform and architecture matrix matches the desktop release: macOS 14+
Apple silicon, Windows 11 24H2+ x64, Fedora 43 x86-64 and Ubuntu 24.04 x86-64. Support an
interactive SSH shell and a noninteractive command suitable for an agent. Support profile
discovery and a portable profile file so a fresh headless host does not need the GUI to select
its target.

Existing GUI and VS Code behavior, desktop sessions, browser forwarding, profile-file contents
and remote SSH server configuration remain unchanged. A remote command may change remote data
when the caller requests it. This feature does not install an editor, change IAM permissions,
provision a shared OS identity, copy SSO tokens, or
provide a browser automation service. Other operating systems and architectures are out of scope.

## Design

### Terms

| Term | Meaning |
| --- | --- |
| Shell | An interactive SSH session with terminal input, output and terminal sizing. |
| Command | One explicitly supplied remote command executed through SSH without requiring a terminal. |
| Profile | Existing local SSM Connect profile data or a validated portable profile file. |

### Interface and authentication

Add a Swift executable target to `SSMConnectKit/Package.swift`. Its thin terminal
interface calls shared Swift profile, AWS and transport workflows directly. Extract reusable
access preparation from the editor path instead of invoking `openEditor` or requiring an editor.
Provide a per-platform composition for tool discovery, private files, process identity and
terminal handling. The existing private helper protocol is not a public CLI, and on macOS has
no production command composition. A CLI-owned process therefore needs an owner check supported
on all three platforms; the current macOS app-bundle-only owner must keep working unchanged.

The CLI lists available local profiles and identifies each by stable ID and name. A connection
selects one profile explicitly by ID, an unambiguous name, or a portable file path. Ambiguous or
invalid selections fail without contacting AWS. A portable file is read and validated without
attaching it to or modifying the app's local profile store. Portable documents have their own
UUID distinct from the local profile UUID (`SSMConnectKit/Sources/SSMConnectDomain/PortableProfile.swift:59-77`):
persist any CLI target binding under the selected source kind and stable ID, and compare the
account, role, SSO authority, region, tag selector and resolved user before reuse. An ID reused
with changed identity must fail closed instead of inheriting the old target's approval.

The proposed executable is `ssm-connect-cli`, leaving the existing desktop executable name
unchanged. Its interface is:

```text
ssm-connect-cli profiles [--json]
ssm-connect-cli shell (--profile <id-or-name> | --profile-file <path>)
ssm-connect-cli exec (--profile <id-or-name> | --profile-file <path>) -- <remote-command>
ssm-connect-cli review-replacement (--profile <id-or-name> | --profile-file <path>)
ssm-connect-cli approve-replacement (--profile <id-or-name> | --profile-file <path>) --previous <instance-id> --replacement <instance-id> --user <user>
```

`profiles --json` returns `{"schema_version":1,"profiles":[{"id":"...","name":"..."}]}`.
The CLI reads the app's actual user-scoped profile store on each platform without changing the
selected GUI profile. In particular, macOS needs the app's preferences domain, not the CLI
process's default domain. A missing or unreadable local store is reported explicitly; a portable
file can still be selected independently. No profile contents or SSO tokens enter the listing.

The shell operation opens an interactive SSH session. The command operation sends the user-supplied
remote command to the mapped workstation user and streams stdout and stderr. CLI diagnostics go
to stderr, not the command's stdout; remote stderr can share that stream with SSH diagnostics.
A terminal is allocated only for the interactive form.
Command text is one explicit remote shell command string; the CLI passes it as one SSH argument
without locally evaluating it. The caller is responsible for remote-shell syntax. Native tests
must exercise spaces, quotes, Unicode and empty inputs on Windows and POSIX, as process argument
handling differs across platforms.

OpenSSH returns the remote exit status or 255 on transport failure
([ssh(1)](https://man.openbsd.org/ssh.1#EXIT_STATUS)). Consequently a remote exit of 255 cannot
be distinguished from SSH failure using the process exit code alone. The CLI preserves that
behavior and documents 255 as ambiguous; it never reports it as success.

Use the profile's account, SSO start URL, SSO region, resource region, tag selector and mapped or explicitly configured
user. Reuse the shared auth and SSH-over-SSM services and the bundled Session Manager plugin.
If authorization needs interaction, exit nonzero and identify the profile and SSO authority to
refresh; show an AWS CLI session name only when it can be resolved unambiguously from local config.
Do not open a browser, ask for a password, or start a second authentication workflow.
Once the session is refreshed, a new invocation can connect. Do not copy tokens or keys, print
credentials, disable TLS or fall back to a public IP or shared OS user.

Use an owner-only ephemeral SSH key and authorize it with EC2 Instance Connect for each channel.
Check the target is unique and unchanged, and preserve the existing SSH host-key policy
(`SSMConnectKit/Sources/SSMConnectWorkflow/RemoteSSH.swift:111-113`). A changed host key fails.
First use accepts a previously unseen key as the existing editor policy does, and documents that
trust-on-first-use is not independent verification. Store the key in an owner-only known-hosts
file and serialize concurrent updates; never replace a changed key automatically.
An instance replacement requires an explicit confirmation bound to the displayed profile, account,
region, old instance, new instance and user. `review-replacement` displays those values without
changing the binding. `approve-replacement` requires the exact displayed old instance, new instance
and user, re-resolves the selected profile and target, and refuses changed values. A later shell or
command prepares a new channel. Shell and command invocations never approve a replacement implicitly.
Do not treat first use as proof of the remote host's identity.

### Lifetime and failures

The foreground owner keeps the key and any lease valid only while its connection
is active. On normal exit, cancellation or startup failure it closes owned processes and removes
its own temporary material. An unexpected owner death must make the lease unusable; a later run
may clean up only material it can prove is its own. SSH, plugin or AWS failures return nonzero
and an actionable diagnostic. A remote command's failure is not reported as CLI success.

Concurrent invocations must not replace one another's key or lease, and cancellation of one
must not close the other or an existing GUI/editor session. A changed profile or target during
preparation fails closed. Retry starts a fresh attempt and does not duplicate a live channel.
Upgrade or rollback must leave existing GUI-owned leases and settings untouched; an incompatible
helper or lease must fail before an AWS call.

Standalone CLI release artifacts for each supported platform must not require installing the GUI
package or its Qt, WPF or desktop-session dependencies. Each package must locate a same-build plugin
and proxy, include required runtime libraries and notices, and preserve the existing release's
signing and integrity checks. Installation must not require the user to install a Swift toolchain.
The CLI must operate without a display, editor, browser or desktop session.

When the workstation is stopped, the CLI reports that state and exits without starting it.

## Acceptance Criteria

- [ ] AC-01: On each supported platform without a display or editor, a user can select an existing local profile or a validated portable profile and reach the mapped workstation user with an interactive shell.
- [ ] AC-02: A noninteractive caller can run an explicitly supplied remote command and receive stdout, stderr and OpenSSH's exit status, with exit code 255 documented as ambiguous.
- [ ] AC-03: Expired SSO, ambiguous or invalid profiles, unavailable dependencies and denied AWS authorization produce actionable nonzero failures without an interactive browser or credential disclosure.
- [ ] AC-04: The connection uses the profile's account, selector and user through SSH over SSM, with a temporary key and host-key checking; a changed target or host key cannot be silently accepted.
- [ ] AC-05: Concurrent CLI connections and an existing GUI/editor connection retain independent ownership, and ending one does not disrupt the others.
- [ ] AC-06: Normal exit, cancellation, failure and owner death leave no usable CLI-owned access after the owner ends, without deleting another session's state.
- [ ] AC-07: Existing GUI and editor flows and settings remain usable across CLI installation, upgrade and rollback on each supported platform.
- [ ] AC-08: Help and user documentation explain profile selection, shell and command invocation, authentication recovery, target verification and the selected stopped-workstation behavior.
- [ ] AC-09: CLI use follows the definitions of shell, command and profile in this document.
- [ ] AC-10: Standalone release artifacts for every supported platform provide a usable CLI and its compatible dependencies without installing the GUI package or a Swift toolchain.
- [ ] AC-11: A stopped workstation is reported without changing its power state.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | On each supported platform without a graphical session, VS Code or DCV, use a local profile and a portable file against an explicitly authorized test workstation; verify interactive input, output, resize and mapped user. |
| AC-02 | On each supported platform run a command with distinct stdout and stderr and exit codes 0, 7 and 255; separately induce an SSH failure and verify both 255 outcomes are treated as ambiguous. Test spaces, quotes, Unicode and empty inputs without local shell evaluation. |
| AC-03 | Per-platform tests use missing dependencies, expired SSO, denied authorization, duplicate names and malformed files; assert no AWS call for preflight failures, no browser launch, nonzero results and no seeded secrets in output or state. Verify the app's real profile store is read without modifying its selection and the JSON profile listing has only the documented fields. |
| AC-04 | With fake AWS and SSH services, verify account, instance, user and stable profile binding and per-channel key authorization; reject an unexpected instance, changed host key and unapproved replacement. Verify review displays the old and new targets, explicit approval succeeds only for an unchanged candidate, and shell and command never approve it. Repeat SSH-over-SSM on each supported platform against an authorized disposable workstation. |
| AC-05 | Automated concurrent-session tests and an authorized integration scenario on each supported platform keep two CLI sessions and one existing GUI/editor session alive while each CLI session is stopped in turn. |
| AC-06 | Tests inject cancellation and failures before and after each resource creation, plus process death; verify owner checks, cleanup and another session's retained files and transport. |
| AC-07 | Native install, upgrade and rollback tests on each supported platform preserve seeded GUI settings and an unrelated lease; existing editor and GUI regression suites pass. |
| AC-08 | Run the documented commands in clean headless environments on each supported platform, including authentication and target-change failure paths, and compare the help with the supported interface. |
| AC-09 | Check help, documentation and tests use the glossary meanings and distinguish interactive shell from noninteractive command execution. |
| AC-10 | Build the standalone macOS, Windows, Fedora and Ubuntu release artifacts through their actual publication paths; inspect contents and signatures or checksums as applicable, install on clean matching hosts and run the CLI without Swift or a GUI. |
| AC-11 | Use a stopped authorized test workstation and fake AWS services to verify a nonzero diagnostic and that no start operation is requested. |

## Tasks

None yet; written once the document is planned.

## Open Questions

### Q1: How should the standalone CLI be distributed?

**Recommendation:** A. Archives are straightforward to install without the desktop packages.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Archives** | A macOS and Linux tarball per supported platform, and a Windows ZIP, each with a checksum; macOS stable binaries are signed and notarized. | Users unpack and place the executable themselves. |
| **B. Native installers** | A macOS installer package, Windows MSI, Fedora RPM and Ubuntu DEB, independent of desktop installation, with checksums and macOS stable signing and notarization. | Each installer needs its own installation, upgrade and removal tests. |

**Why this is yours:** This chooses the installation and release experience.

### Q2: How should concurrent processes publish workstation bindings?

**Recommendation:** A. One short cross-process lock makes first binding and replacement approval
use the same rule.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Locked transaction** | Each process locks the binding, validates the expected prior value, and atomically publishes its change. Unreadable or incompatible state fails closed. | Processes contend briefly for a lock and must recover safely after an interrupted writer. |
| **B. Atomic compare-and-swap** | A process publishes only if the binding still has the expected prior value, without holding a lock across the transaction. Unreadable or incompatible state fails closed. | The implementation needs a portable conditional-publication mechanism and conflict handling. |

**Why this is yours:** This chooses how parallel connections and replacement approvals coordinate.

### Q3: Should a dispatched command ever be retried automatically?

**Recommendation:** A. A transport failure can leave the remote outcome unknown; repeating a command
could repeat its side effects.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Never replay** | The CLI never automatically replays a dispatched command; the caller decides whether an uncertain outcome is safe to retry. | A caller must handle recovery. |
| **B. Explicit unsafe retry** | A caller may opt in to automatic replay after a transport failure. Without that opt-in, the CLI never replays a dispatched command. | An opted-in command can execute more than once, and the CLI needs retry limits and documentation. |

**Why this is yours:** This determines whether automation can repeat remote side effects.

### Q4: How quickly must access end after the foreground owner is killed?

**Recommendation:** A. The existing editor proxy polls every 250 ms and allows a five-second
termination grace period.

| Option | You get | It costs |
| --- | --- | --- |
| **A. Six seconds** | On a responsive host, new channels are refused immediately and the owned transport ends within six seconds. | Native tests must verify the bound on each platform. |
| **B. Thirty seconds** | The same refusal and termination guarantee with a 30-second bound on a responsive host. | An existing channel can remain usable longer after owner death. |

**Why this is yours:** This sets the exposure window for a killed connection owner.

### Q5: How should the CLI handle SSO token refresh alongside other clients?

**Recommendation:** A. Read the existing login without writing its shared cache, and ask for an
external refresh when it expires.

| Option | You get | It costs |
| --- | --- | --- |
| **A. External refresh** | The CLI reads a valid shared SSO token but never refreshes or writes it; a user refreshes the login externally when needed. | Connections cannot silently renew an expiring token. |
| **B. Separate CLI login** | The CLI uses a separately established, isolated SSO cache and may silently refresh that cache without altering the desktop or AWS CLI login. | A user must establish and maintain another login, and the CLI needs isolated cache configuration and tests. |

**Why this is yours:** This chooses whether headless and desktop clients share a login and how renewal works.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-07 | R-1 | spec | `dcc7b7e8621ce6a7260328bea3bc473bc0c9db18` | gpt-6.1-sol | procedural | Blocking and should-fix findings; revision required. |

### R-1

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter covers; Design / Interface and authentication, lines 114-120
EVIDENCE: The design introduces a Swift executable target, but covers lists individual existing source directories and omits the new executable's source directory. The pinned feature-document standard requires coverage of every path that can affect the feature. Changes to the CLI entrypoint would therefore escape the binary's coverage-based freshness and cleanliness checks.
PROPOSAL: Name the executable target's source path and include it in covers, together with any new CLI build or verification scripts.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Context / Background, lines 81-85; Design / Lifetime and failures, lines 197-201; AC-10; Test Plan / AC-10
EVIDENCE: The pinned delivery convention requires each affected artifact and its build and publication path to be named. The document requires standalone artifacts but names no CLI package formats, asset names or publishing routes. The existing routes publish GUI artifacts, as listed in .github/workflows/ci.yml:15-19; scripts/release.sh:200-201 packages the application bundle. Calling the proposed routes "actual publication paths" does not identify what AC-10 must exercise.
PROPOSAL: Record the standalone artifact formats and map each to its planned build script, publication job and integrity checks. Raise unresolved distribution choices as owner questions.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 122-129 and 170-180; Design / Lifetime and failures, lines 191-195; AC-04 and AC-05; Test Plan / AC-04 and AC-05
EVIDENCE: Persistent target bindings are required, but their publication and recovery rules are undefined. Serialization is specified only for known-hosts updates. Two first-use processes can resolve different instances before either publishes a binding, and concurrent replacement approvals can race between validation and publication. The document also leaves interrupted binding writes and incompatible binding versions undefined. The existing EditorRecoveryStore.swift:56-59 provides a read-modify-write operation, not a cross-process transaction.
PROPOSAL: Define atomic binding publication with an expected previous value, including first use and approval, and fail closed on unreadable or incompatible state. Add concurrent publication and interrupted-write scenarios to AC-04's proof.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 41-44; Scope, lines 97-98; Design / Interface and authentication, lines 148-160; Design / Lifetime and failures, lines 185-195; AC-02; Test Plan / AC-02
EVIDENCE: Scope allows commands to change remote data, while Design says retry starts a fresh attempt and does not duplicate a live channel. A command can finish its side effect before the transport fails to deliver its exit status. Retrying then can repeat the operation without duplicating any live channel. The document defines neither replay behavior after dispatch nor a proof for this uncertain outcome.
PROPOSAL: Specify that the CLI never automatically replays a dispatched command and that transport failure can leave its remote outcome unknown. Test a disconnect after an observed side effect but before exit-status delivery, verifying that execution occurs only once.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 41-43; Design / Interface and authentication, lines 162-167; AC-03; Test Plan / AC-03
EVIDENCE: The design prohibits starting another authentication workflow, but AC-03's proof checks only browser launch, nonzero results and secret disclosure. ClientAuthProvider.swift:39-44 falls back to signIn, and lines 56-57 start device authorization. Suppressing openURL still permits registration, device authorization and polling, followed by an eventual nonzero result. That wrong implementation could pass the stated proof.
PROPOSAL: Assert that headless authentication never invokes RegisterClient, StartDeviceAuthorization or device-code polling. Cover missing tokens, expired tokens and rejected silent refresh while retaining permitted silent refresh behavior.

FINDING: F-06
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 117-120; Design / Lifetime and failures, lines 185-195; AC-05 and AC-06; Test Plan / AC-05 and AC-06
EVIDENCE: AC-06 requires owner death to leave no usable CLI-owned access, but its proof does not explicitly require killing the actual foreground process on each supported platform or observing surviving SSH and plugin processes. Mocked owner checks can pass while native children remain usable. The design also specifies no revocation deadline; the existing EditorProxy.swift:114-126 uses polling and a termination grace period.
PROPOSAL: Define the permitted revocation interval and require native forced-owner-death scenarios on every supported platform. Observe transport termination and refusal of new channels while another CLI session and the GUI/editor session remain usable.

FINDING: F-07
KIND: factual
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 131-160; AC-03 and AC-08; Test Plan / AC-03 and AC-08
EVIDENCE: The pinned AGENTS.md requires conventions/terminal-output.md for terminal interfaces. That standard requires labelled status output, plain non-TTY output, documented plain controls, NO_COLOR behavior and output-mode verification. The proposed interface defines streams and JSON fields but omits those requirements and their checks.
PROPOSAL: Apply the terminal-output contract to CLI-generated diagnostics and human-readable listings, preserving remote command bytes. Add verification for redirected output, plain rendering, NO_COLOR values and undecorated JSON.

FINDING: F-08
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 36-43 and 46; Scope, lines 96-100; Design / Interface and authentication, lines 162-167; Design / Lifetime and failures, lines 191-195; AC-05 and AC-07; Test Plan / AC-05 and AC-07
EVIDENCE: Concurrent CLI processes reuse authentication services that can update the same SSO cache as the GUI or external login workflow. ClientAuthProvider.swift silently refreshes and writes the result, while SSOCacheReader.swift:37-67 replaces matching token and registration fields without checking whether the cache changed during the request. A delayed refresh can overwrite a newer login. The design addresses concurrent keys and leases but leaves this shared write boundary undefined.
PROPOSAL: Settle how CLI refresh handles concurrent refresh and external login without overwriting newer credentials. Add a controlled race test in which a login replaces the cache before an older refresh completes, then verify the newer session remains usable.

## Sources

- [Remote VS Code specification](https://github.com/vhco-pro/ssm-connect/blob/cbd7afed5a45c9b836d08370ba6e8ae377b7ca4e/docs/specs/remote-vscode.spec.md): existing lease ownership, SSM transport and replacement boundaries.
- [OpenSSH ssh(1)](https://man.openbsd.org/ssh.1#EXIT_STATUS): command execution and the 255 exit-status ambiguity.
