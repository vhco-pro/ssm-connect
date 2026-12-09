---
status: in-progress
status_description: "Implementation under way on feat/headless-cli."
issue: null
branch: feat/headless-cli
goal: "Open an authenticated workstation shell or run a command from a headless macOS, Windows or Linux client."
covers:
  - LICENSE
  - Makefile
  - SSMConnect/
  - contracts/
  - linux/
  - windows/
  - SSMConnectKit/
  - packaging/
  - project.yml
  - scripts/
  - .github/workflows/
  - README.md
  - docs/specs/logical-workstation-replacement.spec.md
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
process and packaging work. Where a choice has a precedent in the existing product, the CLI follows
it. It ships through the same release channels as the app, in its own packages. It refreshes SSO
silently the way the editor proxy does and never starts a browser or device login; an expired login
needs an external sign-in. Like the app since replacement review was removed, it follows whichever
single running instance the profile resolves to, with per-instance host-key trust, and reports a
profile matching several instances as ambiguous, as the app does. On owner death, including during
startup, the
CLI's own connections end within the proxy's existing polling and grace bounds; a pushed key stays
authorized for up to 60 seconds, usable only by the same OS user. A dispatched command is never replayed
automatically. A stopped workstation is not started. The CLI keeps OpenSSH's exit-status behavior,
including the ambiguity of exit code 255.

Existing GUI, editor, desktop and browser flows stay unchanged. The CLI must not require VS Code
or DCV and must not copy credentials from another machine. It uses a private temporary key and
the current account's identity rather than a shared fallback user.

The proposed checks cover real shell and command execution, session cleanup, authorization,
concurrent use and SSH isolation on each supported platform without a display. They are
planned, not observed. On the tooling server at `76f3755`, `swift test --package-path SSMConnectKit`
in the project's `ssm-connect-swift:6.4.2-fedora43` image (`packaging/linux/build-packages.sh:72-74`)
passed except one `ssh-keygen` round-trip test, which failed only because the container user had no
account entry and passed when rerun as the image's own user. That proves nothing yet about the CLI
on any platform. The owner accepted the R-5 revision. A later re-review, prompted by an unrelated Windows
change on the default branch, raised gaps that this revision closes, so the spec needs a new review
and a renewed acceptance. Since that acceptance: `--profile` uses the app's last applied profile and
only warns when its attached file has changed or cannot be used, while `--profile-file` reads the
file as it is now; the CLI alone picks the SSO cache entry with the latest expiry; the CLI trusts
only its own known-hosts file; startup also ends on owner death; and artifacts are proven before
merge by a preview prerelease, with signing and store publication checked on the first release.
Every failure or cancellation of `shell` and `exec` exits 255, so codes 0 to 254 always come from
the remote command; `profiles` reports a missing store as an empty list and an unreadable one as an
error. The Homebrew formula needs a separate PR in the `vhco-pro/homebrew-tap` repository, merged
by the owner before the first release with the CLI. Acceptance would authorize task planning,
implementation on a feature branch and opening that tap PR, not release, merge or live workstation
access.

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
(`SSMConnectKit/Sources/SSMConnectWorkflow/RemoteDevelopmentStateMachine.swift:254-257`).
The private helper provides no commands on macOS (`SSMConnectKit/Sources/SSMConnectHelper/main.swift:30-38`).
Its Windows and Linux lease owner is process-based, while macOS checks an application bundle
(`SSMConnectKit/Sources/SSMConnectWorkflow/LeaseOwner.swift:39-60`;
`SSMConnectKit/Sources/SSMConnectMacOS/RemoteSSHBridge.swift:10-22`).
The existing Fedora desktop package requires Qt and systemd (`packaging/linux/ssm-connect.spec:22-27`).
Its build uses a static Swift runtime but still links system libcurl and builds separately for
Fedora and Ubuntu (`packaging/linux/build-packages.sh:57-76`). Windows packages the Swift runtime
DLLs (`packaging/windows/Build-Release.ps1:114-161`); macOS signs embedded helpers
(`project.yml:61-107`). The release workflow publishes a macOS ZIP that the Homebrew tap's cask
follows, a Windows per-user MSI with a WinGet manifest, and Fedora and Ubuntu packages
(`.github/workflows/ci.yml:15-19`; `README.md:69-100`). The tap's own `sync-cask` job follows the
latest release, and a separate `winget` job submits the validated manifest
(`.github/workflows/ci.yml:310-311,404-437`). These are existing release paths, not proof of a CLI
package.

The app no longer asks for review when a workstation is replaced. It follows the single running
instance that the profile's account, role, regions, tag and SSH user resolve to, still refuses a
changed profile or user, never starts a stopped instance, and keeps per-instance host-key trust
(`docs/specs/logical-workstation-replacement.spec.md`, section 11).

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
interface calls shared Swift profile, AWS and transport workflows directly. Command-line parsing,
subcommands, validation, help and shell completion use Apple's
[swift-argument-parser](https://github.com/apple/swift-argument-parser), pinned with `exact:` like
the package's other dependencies (`SSMConnectKit/Package.swift:18-25`), at 1.8.2 when planned. Only
the CLI target depends on it. The CLI does not hand-roll argument parsing. Extract reusable
access preparation from the editor path instead of invoking `openEditor` or requiring an editor.
Provide a per-platform composition for tool discovery, private files, process identity and
terminal handling. The existing private helper protocol is not a public CLI, and on macOS has
no production command composition. A CLI-owned process therefore needs an owner check supported
on all three platforms; the current macOS app-bundle-only owner must keep working unchanged.

The CLI lists available local profiles and identifies each by stable ID and name. A connection
selects one profile explicitly by ID, an unambiguous name, or a portable file path. An ambiguous or
unknown `--profile` name or ID, an invalid `--profile-file`, and a local profile that cannot be
loaded fail without contacting AWS. `--profile` uses the profile as last applied in the
app's store, which is what the app itself connects with. For a profile attached to an external file,
an unapplied change, or a file that is unavailable, malformed, invalid or has a changed document
identity, does not change the target: the CLI connects with the applied profile, never applies the
change, and warns on stderr that the file differs or cannot be used, as the app retains the last good
profile in each of these cases (`SSMConnectKit/Sources/SSMConnectWorkflow/ProfileStore.swift:304-336`; `README.md:125-137`).
`--profile-file` uses the file's current contents. A portable file is read and validated without
attaching it to or modifying the app's local profile store. Portable documents have their own
UUID distinct from the local profile UUID (`SSMConnectKit/Sources/SSMConnectDomain/PortableProfile.swift:59-77`):
each invocation reads the selected profile afresh and keeps no target binding between
invocations, so an ID reused with changed identity inherits nothing.

The proposed executable is `ssm-connect-cli`, leaving the existing desktop executable name
unchanged. Its interface is:

```text
ssm-connect-cli [--ascii] profiles [--json]
ssm-connect-cli [--ascii] shell (--profile <id-or-name> | --profile-file <path>)
ssm-connect-cli [--ascii] exec (--profile <id-or-name> | --profile-file <path>) -- <remote-command>
```

The source code lives in a new `SSMConnectCLI` executable target in
`SSMConnectKit/Sources/SSMConnectCLI/`.

`profiles --json` returns `{"schema_version":1,"profiles":[{"id":"...","name":"..."}]}`.
The CLI reads the app's actual user-scoped profile store on each platform without changing the
selected GUI profile. In particular, macOS needs the app's preferences domain, not the CLI
process's default domain. A missing store, the normal state on a host where the app never ran, is
an empty result: `profiles` exits 0, prints a note that no local profiles exist, and `--json` prints
`{"schema_version":1,"profiles":[]}`. An unreadable or corrupt store is a failure: `profiles` exits 1
with a diagnostic on stderr and nothing on stdout, also with `--json`. In either case a portable
file can still be selected independently. No profile contents or SSO tokens enter the listing.

CLI-generated output follows the terminal-output standard at the repository's pinned docs revision.
Diagnostics and human-readable listings use the labelled status words and symbols. The global
`--ascii` option selects the standard's ASCII status words for CLI-generated status only; profile
names, paths and remote bytes are never transliterated. They add colour only on a TTY when `NO_COLOR` is absent or empty, and stay
append-only plain text on a non-TTY stream. JSON output and remote command bytes are never
decorated or rewritten.

The shell operation opens an interactive SSH session. The command operation sends the user-supplied
remote command to the mapped workstation user and streams stdout and stderr. CLI diagnostics go
to stderr, not the command's stdout; remote stderr can share that stream with SSH diagnostics.
A terminal is allocated only for the interactive form.
Command text is one explicit remote shell command string; the CLI passes it as one SSH argument
without locally evaluating it. The caller is responsible for remote-shell syntax. An empty
command is refused before any AWS call, because OpenSSH would otherwise open a shell. Native tests
must exercise spaces, quotes, Unicode and empty inputs on Windows and POSIX, as process argument
handling differs across platforms.

OpenSSH returns the remote exit status or 255 on transport failure
([ssh(1)](https://man.openbsd.org/ssh.1#EXIT_STATUS)). Consequently a remote exit of 255 cannot
be distinguished from SSH failure using the process exit code alone. The CLI preserves that
behavior and documents 255 as ambiguous; it never reports it as success. Like `ssh` itself, `shell`
and `exec` exit 255 for every failure the CLI generates, including usage errors, refusals before any
AWS call, SSO, AWS and resolution failures, a stopped workstation and the unknown outcome after a
transport drop, and cancellation by SIGINT, SIGTERM or Windows Ctrl-C before or after dispatch.
Exit codes 0 to 254 therefore only ever come from the remote command, and an exit other than 255
means the command ran. `profiles` exits 0 on success and 1 on failure. swift-argument-parser exits
64 on usage and validation errors by default; the CLI maps parser errors to these codes instead, and
an error that belongs to no subcommand, such as a missing or unknown subcommand, exits 255.

Once a command has been dispatched, the CLI never replays it, as OpenSSH does not. A transport
failure after dispatch can leave the remote outcome unknown; the diagnostic says so, and the caller
decides whether a retry is safe.

Use the profile's account, SSO start URL, SSO region, resource region, tag selector and mapped or explicitly configured
user. Reuse the shared auth and SSH-over-SSM services and the bundled Session Manager plugin.
Authorization uses the same non-interactive path as the editor proxy: reuse a valid cached token,
otherwise refresh it silently with the cached refresh token and write it back, and otherwise fail
with sign-in required (`SSMConnectKit/Sources/SSMConnectAWS/ClientAuthProvider.swift:47-54,66-91`;
`SSMConnectKit/Sources/SSMConnectWorkflow/EditorProxy.swift:58`). The CLI never calls client
registration, device authorization or device-code polling. When several cache files match the
profile's start URL and region, for example the app's file keyed by start URL and an AWS CLI
session-name file written by an external sign-in, the CLI uses the one with the latest expiry.
The existing reader returns the first match in directory order
(`SSMConnectKit/Sources/SSMConnectAWS/SSOCacheReader.swift:77-91`). Only the CLI uses the
latest-expiry rule; the app and editor proxy keep their current selection, so GUI behavior does not
change. A silent refresh writes back to the file the CLI read.
If authorization needs interaction, exit 255 and identify the profile and SSO authority to
refresh; show an AWS CLI session name only when it can be resolved unambiguously from local config.
Do not open a browser, ask for a password, or start a second authentication workflow.
Once the session is refreshed, a new invocation can connect. Do not copy tokens or keys, print
credentials, disable TLS or fall back to a public IP or shared OS user.

Each invocation runs OpenSSH with `-F` and a private generated configuration, so user and system
SSH configuration are not read ([ssh(1)](https://man.openbsd.org/ssh.1)). That configuration sets
`ControlMaster no` and `ControlPath none`, so no connection is shared with an unowned master
([ssh_config(5)](https://man.openbsd.org/ssh_config.5#ControlMaster)). `-F` does not remove the
default global known-hosts files: `ssh -G -F /dev/null example.invalid` still lists
`/etc/ssh/ssh_known_hosts` and `/etc/ssh/ssh_known_hosts2`. The configuration therefore sets
`GlobalKnownHostsFile none` and `UserKnownHostsFile` to the CLI's own file, which is the only
host-key trust source.

Use an owner-only ephemeral SSH key and authorize it with EC2 Instance Connect for each channel.
Resolve the profile's selector with the app's resolver, which counts pending, running, stopping
and stopped instances together; none fails, and more than one fails as ambiguous, even when only
one of them is running (`SSMConnectKit/Sources/SSMConnectAWS/ClientServices.swift:31-42`). A single
match that is not running is reported in its state. A different
instance ID than earlier runs is followed without review, as the app does. Preserve the existing
SSH host-key policy
(`SSMConnectKit/Sources/SSMConnectWorkflow/RemoteSSH.swift:111-113`). A changed host key fails.
First use accepts a previously unseen key as the existing editor policy does, and documents that
trust-on-first-use is not independent verification. Store the key in an owner-only known-hosts
file and serialize concurrent updates; never replace a changed key automatically.
Host keys are keyed by instance ID, so a replacement instance gets first-use trust of its own.
Do not treat first use as proof of the remote host's identity.

### Lifetime and failures

The foreground owner keeps any lease valid only while its connection is active. Owned transports follow the editor proxy's existing currency check: a new channel is
refused as soon as the owner is no longer live, and an existing one is polled every 250 ms, asked
to stop, and forced after a five-second grace period
(`SSMConnectKit/Sources/SSMConnectWorkflow/EditorProxy.swift:105-135`). The editor proxy starts
that watchdog only after authorization and `StartSession` return (`EditorProxy.swift:70-101`); the CLI
watches its owner from the start of preparation instead. If the owner dies first, preparation is
cancelled, the proxy exits nonzero so SSH ends, and a session returned after cancellation is
terminated without starting the plugin. On a responsive host, owned transports therefore end within
six seconds of owner death, during startup or an established connection. This bound covers transports the CLI owns. EC2
Instance Connect keeps a pushed public key usable for 60 seconds
([SendSSHPublicKey](https://docs.aws.amazon.com/ec2-instance-connect/latest/APIReference/API_SendSSHPublicKey.html)),
and a force-killed owner cannot run the key's own cleanup
(`SSMConnectKit/Sources/SSMConnectWorkflow/SSHAccess.swift:45-46`). The private key stays in an
owner-only per-invocation directory, so only the same OS user could reuse it within that window.
Each run removes leftover key directories whose recorded owner process is no longer live.
Not handled: reuse of a killed run's private key by the same OS user within EC2 Instance Connect's
60-second window (R-3 F-02). On normal exit, cancellation or startup failure it closes owned processes and removes
its own temporary material. An unexpected owner death must make the lease unusable; a later run
may clean up only material it can prove is its own. SSH, plugin or AWS failures return the exit
code above and an actionable diagnostic. A remote command's failure is not reported as CLI success.

Concurrent invocations must not replace one another's key or lease, and cancellation of one
must not close the other or an existing GUI/editor session. A profile or target that changes during
preparation fails closed. Retry starts a fresh attempt and does not duplicate a live channel.
Upgrade or rollback must leave existing GUI-owned leases and settings untouched; an incompatible
helper or lease must fail before an AWS call.

Silent SSO refresh writes the shared AWS SSO cache in the same way the app and the AWS CLI do.

Not handled: a refresh that completes after a newer external login can replace that login's cache
entry, as the existing app can today; the next invocation then refreshes or asks for sign-in
(R-1 F-08).

The CLI ships in its own artifacts through the existing release workflow and channels:

| Platform | Artifact | Build | Publication and integrity |
| --- | --- | --- | --- |
| macOS 14+ arm64 | `ssm-connect-cli-<version>-macos-arm64.zip` | A CLI step beside `scripts/release.sh` | The `macos` job uploads it signed and notarized, and `macos-preview` ad-hoc signed. An `ssm-connect-cli` formula in `vhco-pro/homebrew-tap`, synced as described below. |
| Windows 11 x64 | `SSMConnectCLI-<version>-x64.msi` | A CLI package beside `packaging/windows/Build-Release.ps1` | The `windows` job uploads it with a SHA-256 file and validates a second WinGet manifest, which the `winget` job submits beside the app's. Unsigned like the app's MSI. |
| Fedora 43 x86-64 | `ssm-connect-cli-<version>-fedora43-x86_64.rpm` | `packaging/linux/build-packages.sh` | The `linux` job uploads it with a SHA-256 file. |
| Ubuntu 24.04 amd64 | `ssm-connect-cli-<version>-ubuntu24.04-amd64.deb` | `packaging/linux/build-packages.sh` | The `linux` job uploads it with a SHA-256 file. |

Standalone CLI release artifacts for each supported platform must not require installing the GUI
package or its Qt, WPF or desktop-session dependencies. Each package installs its own same-build plugin
and proxy in a CLI-owned runtime location, such as `/usr/libexec/ssm-connect-cli` on Linux, and
never replaces the app's runtime files (`packaging/linux/build-packages.sh:117-118`). It must
include required runtime libraries and notices, and preserve the existing release's signing and integrity checks.
The Homebrew formula and its sync are a separate change in `vhco-pro/homebrew-tap`, made by this
feature's implementer as its own PR and merged before the first default-branch release that carries
the CLI. The tap's existing cask sync exits early when the cask is current and fails when its ZIP is
missing (`sync-cask.yml` in that repository), and `mark-latest` selects a release by the app's ZIP
only (`scripts/release/release-assets.sh:20-29`). The formula therefore gets its own sync job that
finds the newest stable release carrying the CLI ZIP and compares against the formula's own
version, so a missing CLI ZIP or a current cask neither blocks nor skips the other.
Before merge, the artifacts are proven through a prerelease from the feature PR with the
`release:preview` label, which runs the same `windows` and `linux` jobs and the ad-hoc
`macos-preview` job without publishing to Homebrew or WinGet (`.github/workflows/ci.yml:6-27`).
Developer ID signing, notarization, the Homebrew formula sync and the WinGet submission run only
for a release from the default branch and are checked on the first release after merge. Installation must not require the user to install a Swift toolchain.
The CLI must operate without a display, editor, browser or desktop session.

When the workstation is stopped, the CLI reports that state and exits without starting it.

## Acceptance Criteria

- [ ] AC-01: On each supported platform without a display or editor, a user can select an existing local profile or a validated portable profile and reach the mapped workstation user with an interactive shell.
- [ ] AC-02: A noninteractive caller can run an explicitly supplied nonempty remote command and receive stdout, stderr and OpenSSH's exit status, with every CLI-generated failure exiting 255 and exit code 255 documented as ambiguous; an empty command is refused, and a dispatched command is never replayed automatically.
- [ ] AC-03: Expired SSO, an ambiguous or unknown profile selection, an invalid `--profile-file`, unavailable dependencies and denied AWS authorization produce actionable failures, exiting 255 from `shell` and `exec`, without an interactive browser, device authorization or credential disclosure, while a refreshable cached login is renewed silently, the matching cache entry with the latest expiry is used, and an external sign-in restores access on the same host.
- [ ] AC-04: The connection uses the profile's account, selector and user through SSH over SSM, with a temporary key, per-instance host-key checking against only the CLI's own known-hosts file and no user, system or shared SSH connection configuration; a replaced instance is followed, a profile matching several instances is refused as ambiguous, and a changed host key for the same instance is refused.
- [ ] AC-05: Concurrent CLI connections and an existing GUI/editor connection retain independent ownership, and ending one does not disrupt the others.
- [ ] AC-06: Normal exit, cancellation, failure and owner death end CLI-owned transports within six seconds of the owner ending on a responsive host, and a later run removes a killed run's leftover key, without deleting another session's state.
- [ ] AC-07: Existing GUI and editor flows and settings remain usable across CLI installation, upgrade and rollback on each supported platform, and the CLI never replaces the app's runtime files.
- [ ] AC-08: Help and user documentation explain profile selection, shell and command invocation, authentication recovery, host-key and replacement behavior, attached profile files that have unapplied changes or are unavailable, malformed, invalid or have a changed identity, the exit codes, the `--ascii` option, stopped-workstation refusal, the unknown outcome after a transport failure, and silent SSO refresh.
- [ ] AC-09: CLI use follows the definitions of shell, command and profile in this document.
- [ ] AC-10: Standalone release artifacts for every supported platform provide a usable CLI and its compatible dependencies without installing the GUI package or a Swift toolchain, proven before merge by a preview prerelease and, for signing and publication, by the first default-branch release.
- [ ] AC-11: A single matching workstation that is stopped, or in another non-running state, is reported without changing its power state.
- [ ] AC-12: CLI-generated human output follows the terminal-output standard, JSON output and remote command bytes are undecorated, and `profiles` keeps a missing store (exit 0, empty list) distinct from an unreadable one (exit 1, no stdout).
- [ ] AC-13: `--profile` connects with the profile as last applied in the app and warns on stderr when its attached file has an unapplied change or is unavailable, malformed, invalid or has a changed document identity, without applying the change; `--profile-file` uses the file's current contents.

## Test Plan

| Criterion | Proof |
| --- | --- |
| AC-01 | On each supported platform without a graphical session, VS Code or DCV, use a local profile and a portable file against an explicitly authorized test workstation; verify interactive input, output, resize and mapped user. |
| AC-02 | On each supported platform run a command with distinct stdout and stderr and exit codes 0, 7 and 255; separately induce an SSH failure and verify both 255 outcomes are treated as ambiguous. Test spaces, quotes and Unicode without local shell evaluation; verify `exec -- ""` fails before any AWS call and never opens a shell. Drop the transport after a command has written a remote marker but before its exit status arrives; verify exit 255, an unknown-outcome diagnostic and exactly one marker. Verify a usage error, an empty command, expired SSO, an ambiguous profile, a stopped workstation, a missing or unknown subcommand, and cancellation by SIGINT or SIGTERM (Ctrl-C on Windows) before and after dispatch each exit 255. |
| AC-03 | Per-platform tests use missing dependencies, expired SSO, denied authorization, duplicate names, an unknown profile, a malformed `--profile-file` and an unloadable local profile; assert no AWS call for preflight failures, no browser launch, no `RegisterClient`, `StartDeviceAuthorization` or device-code `CreateToken` call, exit 255 from both `shell` and `exec` for every case, and no seeded secrets in output or state. Cover a missing token, an expired token without refresh and a rejected refresh, and verify a refreshable token is renewed silently. Seed an older matching cache file beside a newer AWS CLI session-name file, in both directory orders or with names that force the older file first; verify the newer token is used. With the newer entry expired but refreshable, verify the refreshed token is written to the file that was read and the other file is byte-identical. Verify an external `aws sso login` on the same headless host restores access without copying files. Verify the app and editor proxy still select the first match through their existing paths. Verify the app's real profile store is read without modifying its selection and the JSON profile listing has only the documented fields. |
| AC-04 | With fake AWS and SSH services, verify account, selector, user and per-channel key authorization; refuse no match, several matches and a stopped instance beside a running replacement as ambiguous, and a changed host key for the same instance even when a system known-hosts file trusts it, and follow a replaced instance with first-use trust for its own ID. Seed user and system SSH configuration with a `ControlMaster`/`ControlPath` and a live master for the same host alias; verify the CLI ignores them and each invocation authorizes its own channel. Repeat SSH-over-SSM on each supported platform against an authorized disposable workstation. |
| AC-05 | Automated concurrent-session tests and an authorized integration scenario on each supported platform keep two CLI sessions and one existing GUI/editor session alive while each CLI session is stopped in turn. |
| AC-06 | Tests inject cancellation and failures before and after each resource creation; verify owner checks, cleanup and another session's retained files and transport. On each supported platform, force-kill the real foreground CLI process during a shell, a command and a stalled authorization or `StartSession`; verify SSH and plugin children end within six seconds, a new channel through the dead owner's lease is refused, the next run removes the leftover key directory, and another CLI session and the GUI/editor session stay usable. |
| AC-07 | Native install, upgrade and rollback tests on each supported platform keep a different GUI build installed, preserve seeded GUI settings and an unrelated lease, leave the app's runtime files byte-identical, and open a fresh editor channel after each operation; existing editor and GUI regression suites pass. |
| AC-08 | Run the documented commands in clean headless environments on each supported platform, including authentication and host-key failure paths, and compare the help with the supported interface. |
| AC-09 | Check help, documentation and tests use the glossary meanings and distinguish interactive shell from noninteractive command execution. |
| AC-10 | Before merge, label the feature PR `release:preview`; inspect the four prerelease artifacts' contents and checksums and the validated WinGet manifest, and install each on a clean matching host and run the CLI without Swift or a GUI. After the first default-branch release, verify the macOS ZIP's Developer ID signature and notarization and that the Homebrew formula and submitted WinGet manifest reference the CLI artifacts with matching SHA-256 values. In the tap, run the formula sync against a release without the CLI ZIP and with the cask already current; verify the cask sync still succeeds and the formula is neither failed nor left behind once a CLI ZIP exists. |
| AC-11 | Use a stopped authorized test workstation and fake AWS services with a single stopped, pending or stopping match; verify exit 255, a diagnostic naming the state and that no start operation is requested. |
| AC-12 | Capture success, failure, skipped and empty outcomes from `profiles` and diagnostics in Unicode and with `--ascii`, on a TTY and redirected, with `NO_COLOR` absent, empty, `0` and `1`; assert plain captures contain no ANSI or cursor bytes, `profiles --json` parses against its schema undecorated, and remote command output is byte-identical. With no store, verify exit 0 and the empty JSON list; with a corrupt or unreadable store, verify exit 1, a stderr diagnostic and empty stdout, with and without `--json`. |
| AC-13 | With fake AWS services, attach a profile file, then change it to a different selector without applying it; verify `--profile` resolves the applied selector, exits as the connection does and warns on stderr, the app's store is unchanged, and `--profile-file` resolves the edited selector. Make the file unavailable, then malformed, then valid with a different document identity; verify `--profile` warns and still resolves the applied selector each time. |

## Tasks

- [ ] T1 `SSMConnectKit/Package.swift`, `SSMConnectKit/Package.resolved`, `SSMConnectKit/Sources/SSMConnectCLI/main.swift`, `SSMConnectKit/Sources/SSMConnectCLICore/RootCommand.swift` - add swift-argument-parser pinned `exact: "1.8.2"` for the CLI targets only, a `SSMConnectCLICore` library, the `ssm-connect-cli` executable product and a `SSMConnectCLITests` target; `swift build --product ssm-connect-cli --only-use-versions-from-resolved-file` succeeds and `ssm-connect-cli --help` lists `profiles`, `shell` and `exec` (AC-08)
- [ ] T2 `SSMConnectKit/Tests/SSMConnectCLITests/ExitCodeTests.swift` - failing tests: a missing or unknown subcommand, a usage or validation error, both or neither profile option and `exec -- ""` each exit 255 from `shell` and `exec` before any fake AWS call, and a `profiles` failure exits 1; fail because the command tree does not map errors (AC-02, AC-03)
- [ ] T3 `SSMConnectKit/Sources/SSMConnectCLICore/Commands.swift`, `SSMConnectKit/Sources/SSMConnectCLICore/ExitStatus.swift` - `AsyncParsableCommand` subcommands, a global `--ascii` `@OptionGroup`, mutually exclusive `--profile`/`--profile-file` in `validate()`, and parser and CLI errors mapped to 255 or 1 instead of the library's 64; T2 passes (AC-02, AC-03)
- [ ] T4 `SSMConnectKit/Tests/SSMConnectCLITests/ProfileListingTests.swift` - failing tests: listing a seeded store gives IDs and names only; a missing store exits 0 with a note and `{"schema_version":1,"profiles":[]}`; a corrupt or unreadable store exits 1 with empty stdout, with and without `--json`; Unicode and `--ascii` status, TTY and redirected captures and `NO_COLOR` absent, empty, `0` and `1` follow the terminal-output standard; the GUI selection is unchanged (AC-01, AC-03, AC-12)
- [ ] T5 `SSMConnectKit/Sources/SSMConnectCLICore/ProfileCatalog.swift`, `SSMConnectKit/Sources/SSMConnectCLICore/TerminalOutput.swift` - read the app's store through the platform key-value store (Linux XDG state, Windows store, macOS app preferences domain) without writing it, and render status per the terminal-output standard; T4 passes (AC-01, AC-12)
- [ ] T6 `SSMConnectKit/Tests/SSMConnectCLITests/ProfileSelectionTests.swift` - failing tests: selection by ID and unambiguous name, duplicate names and unknown profiles refused before AWS; `--profile-file` validated without attaching or writing the store; an attached file with an unapplied change, or unavailable, malformed, invalid or with a changed document identity resolves the applied profile and warns on stderr, while `--profile-file` resolves the edited file (AC-03, AC-13)
- [ ] T7 `SSMConnectKit/Sources/SSMConnectCLICore/ProfileSelection.swift` - selection over `ProfileStore` and `PortableProfileFiles` without applying pending files; T6 passes (AC-03, AC-13)
- [ ] T8 `SSMConnectKit/Tests/SSMConnectAWSTests/SSOCacheSelectionTests.swift` - failing tests: with an older matching file forced first and a newer AWS CLI session-name file, in both orders, the CLI selection picks the newer token; refreshing an expired but refreshable newer entry writes back to the file read and leaves the other byte-identical; the default reader still returns the first match (AC-03)
- [ ] T9 `SSMConnectKit/Sources/SSMConnectAWS/SSOCacheReader.swift`, `SSMConnectKit/Sources/SSMConnectAWS/ClientAuthProvider.swift` - an opt-in latest-expiry selection that also fixes the write-back target, used only by the CLI's auth provider, with no device authorization path; T8 passes and existing AWS tests pass (AC-03)
- [ ] T10 `SSMConnectKit/Tests/SSMConnectCLITests/SSHInvocationTests.swift` - failing tests: the private config sets `ControlMaster no`, `ControlPath none`, `GlobalKnownHostsFile none`, the CLI's `UserKnownHostsFile`, `HostKeyAlias <instance-id>`, `StrictHostKeyChecking accept-new`, `BatchMode yes` and the CLI proxy; `ssh` gets `-F`, `-t` for `shell` and `-T` for `exec`, with the remote command as one argument, unmodified for spaces, quotes and Unicode under POSIX and Windows quoting (AC-02, AC-04)
- [ ] T11 `SSMConnectKit/Sources/SSMConnectCLICore/CLISSHInvocation.swift` - generate the configuration and argument vector, reusing `SSHArguments` quoting; T10 passes (AC-02, AC-04)
- [ ] T12 `SSMConnectKit/Tests/SSMConnectWorkflowTests/CLILeaseOwnerTests.swift` - failing tests: a CLI owner identity is recognised on macOS, Linux and Windows by PID and start time, a dead or reused PID is inactive, the proxy admits a lease owned by the live CLI and refuses it once the owner is gone, and the macOS app and helper owners behave as before (AC-06, AC-07)
- [ ] T13 `SSMConnectKit/Sources/SSMConnectWorkflow/LeaseOwner.swift`, `SSMConnectKit/Sources/SSMConnectProxy/main.swift` - a CLI lease owner on all three platforms, accepted by the proxy beside the existing owners; T12 passes and the existing editor proxy tests pass (AC-06, AC-07)
- [ ] T14 `SSMConnectKit/Tests/SSMConnectWorkflowTests/EditorProxyStartupTests.swift` - failing tests: when a CLI owner dies while authorization or `StartSession` is stalled, the proxy exits nonzero within six seconds without starting the plugin, and a session returned after cancellation is terminated; app-owned leases keep today's order (AC-06)
- [ ] T15 `SSMConnectKit/Sources/SSMConnectWorkflow/EditorProxy.swift` - watch a CLI owner from admission onward and cancel preparation on its death; T14 passes (AC-06)
- [ ] T16 `SSMConnectKit/Tests/SSMConnectCLITests/ConnectionTests.swift` - failing tests with fake AWS, key and SSH ports: none, several and a stopped instance beside a running replacement are refused as ambiguous; a single stopped, pending or stopping match exits 255 naming the state with no start call; each channel pushes its own key; a replaced instance is followed with its own host-key entry; concurrent runs use separate key and lease directories; cancellation and failures before and after each resource remove only the run's own material; a leftover key directory is removed only when its recorded owner is dead; no browser, `RegisterClient` or device authorization call; a transport drop after dispatch exits 255 with an unknown-outcome diagnostic (AC-02, AC-03, AC-04, AC-05, AC-06, AC-11)
- [ ] T17 `SSMConnectKit/Sources/SSMConnectCLICore/CLIConnection.swift`, `SSMConnectKit/Sources/SSMConnectCLICore/CLIRuntimeFiles.swift` - preparation, owner-only key and lease files, known-hosts serialisation, SIGINT, SIGTERM and Ctrl-C handling that exits 255 after cleanup, and leftover cleanup; T16 passes (AC-02, AC-04, AC-05, AC-06, AC-11)
- [ ] T18 `SSMConnectKit/Sources/SSMConnectCLICore/CLIComposition.swift`, `SSMConnectKit/Sources/SSMConnectCLI/main.swift` - per-platform production composition that finds the plugin, proxy and `ssh` in the CLI-owned runtime location and reads the shared SSO cache; on Linux an end-to-end test with stub `ssh`, plugin and AWS endpoints shows `exec` returning 0, 7 and 255, distinct stdout and stderr, and exit 255 on an SSH failure; CI builds and tests the CLI on macOS and Windows (AC-01, AC-02)
- [ ] T19 `SSMConnectKit/Tests/SSMConnectCLITests/OwnerDeathProcessTests.swift` - a process test that force-kills the real CLI during a stub shell, a stub command and a stalled authorization, and checks that SSH and plugin children end within six seconds, a new channel through the dead owner's lease is refused, the next run removes the leftover key directory and another CLI session continues; passes on Linux and in CI on macOS and Windows (AC-05, AC-06)
- [ ] T20 `packaging/linux/build-packages.sh`, `packaging/linux/cli/` - Fedora 43 RPM and Ubuntu 24.04 DEB `ssm-connect-cli` packages with the CLI, same-build plugin and proxy under `/usr/libexec/ssm-connect-cli`, libraries and notices, and no GUI dependency; a container check installs each on a clean image without Swift, runs `ssm-connect-cli --help` and `profiles --json`, and confirms an installed app package's runtime files are byte-identical through install, upgrade and removal (AC-07, AC-10)
- [ ] T21 `scripts/release.sh`, `.github/workflows/ci.yml` - the macOS `ssm-connect-cli-<version>-macos-arm64.zip` in the `macos` and `macos-preview` jobs and the Linux packages with SHA-256 files in the `linux` job; the release script tests pass and a `release:preview` prerelease carries the artifacts (AC-10)
- [ ] T22 `packaging/windows/`, `.github/workflows/ci.yml` - the `SSMConnectCLI-<version>-x64.msi` with its SHA-256 file, a CLI-owned install directory and a second validated WinGet manifest submitted by the `winget` job; a `release:preview` prerelease carries the MSI and the manifest validates (AC-07, AC-10)
- [ ] T23 `vhco-pro/homebrew-tap`: `Formula/ssm-connect-cli.rb`, `.github/workflows/sync-cli-formula.yml` - a separate PR in that repository adding the formula and its own sync that finds the newest stable release with the CLI ZIP and compares against the formula's version; run against a release without the CLI ZIP and with a current cask, the cask sync still succeeds and the formula is neither failed nor left behind (AC-10)
- [ ] T24 `README.md`, `SSMConnectKit/Sources/SSMConnectCLICore/Commands.swift` - help and user documentation for profile selection, attached files, shell and command use, exit codes and 255's ambiguity, the unknown outcome, SSO refresh and external sign-in, host keys and replacement, `--ascii` and stopped-workstation refusal, using this document's terms; a test compares the help with the documented interface (AC-08, AC-09)

## Open Questions

None.

## Review Log

| Date | Review | Kind | Commit | Model | Isolation | Outcome |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-07 | R-1 | spec | `dcc7b7e8621ce6a7260328bea3bc473bc0c9db18` | gpt-6.1-sol | procedural | Blocking and should-fix findings; revision required. |
| 2026-12-08 | R-2 | spec | `e8d0af8d95ba5ab6d709eae863ee124798ca2f56` | gpt-6.1-sol | procedural | One blocking coverage finding and four should-fix findings. |
| 2026-12-08 | R-3 | spec | `8d4457917a3eefe6046e7074ce9b52224b4ee34e` | gpt-6.1-sol | procedural | One blocking coverage finding, two should-fix findings and one nit. |
| 2026-12-08 | R-4 | spec | `9691542be437bd426d6f724b19eff05e0be7b061` | gpt-6.1-sol | procedural | One blocking coverage finding and two nits. |
| 2026-12-08 | R-5 | spec | `158d73899accbbf541ceffc265b25033a455a7b8` | gpt-6.1-sol | procedural | No findings. |
| 2026-12-08 | R-5 | spec | `158d73899accbbf541ceffc265b25033a455a7b8` | n/a | n/a | accepted by owner |
| 2026-12-09 | R-6 | spec | `e0a3f00efd42541342cc9fb91c2fab10d29c930b` | claude-opus-5.5 | procedural | One blocking contradiction, one should-fix finding and one nit. |
| 2026-12-09 | R-7 | spec | `e66d89375f44337b91ce1189f077fa31a0456ee4` | claude-opus-5.5 | procedural | One should-fix finding and one nit. |
| 2026-12-09 | R-8 | spec | `8b3deab4e0dc49a3dff7d36c89282b738ae4eab1` | unknown | procedural | Four should-fix findings and one nit; model identity not attested. |
| 2026-12-09 | R-9 | spec | `4cebeef9a6e202268aa6702620a9ceef02a97310` | unknown | procedural | Two should-fix findings and two nits; model identity not attested. |
| 2026-12-09 | R-10 | spec | `918173a1b143ead5e5019f250cc2159c99e740b4` | unknown | procedural | One nit; model identity not attested. |
| 2026-12-09 | R-10 | spec | `918173a1b143ead5e5019f250cc2159c99e740b4` | n/a | n/a | accepted by owner |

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

### R-2

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / covers; Design / Interface and authentication, lines 125-127 and 197-202
EVIDENCE: covers omits SSMConnectKit/AWSClient/. Package.swift:22 declares that in-tree dependency, and ClientServices.swift:19-23,85-87 delegates SSH session creation to it. Its authentication, request and transport behavior directly affects this feature. The pinned feature-document standard requires every affecting path in covers; changes to this client would escape coverage-based review freshness checks.
PROPOSAL: Add SSMConnectKit/AWSClient/ to covers and check the remaining dependency and packaging inputs for the same omission.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 43-49; Design / Interface and authentication, lines 179-182 and 210-220; Design / Lifetime and failures, lines 225-239; AC-04 through AC-06; Test Plan / AC-04 through AC-06
EVIDENCE: The document requires independently owned transports but does not define whether SSH reads existing user or system configuration or reuses connection masters. RemoteSSH.swift:110-115 sets no connection-sharing controls. OpenSSH can reuse an existing ControlPath even with ControlMaster set to no, bypassing creation of a new proxy-owned transport. The specified concurrency tests do not seed an existing master or inherited sharing settings. See [OpenSSH connection-sharing rules](https://man.openbsd.org/ssh_config.5#ControlMaster).
PROPOSAL: Define how CLI invocations exclude unowned connection sharing, preferably through isolated configuration and disabled sharing. Add a native scenario with an existing master and inherited sharing settings that verifies independent authorization, cancellation and owner-death cleanup.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Terms, Command row; Design / Interface and authentication, lines 159 and 179-186; AC-02 and AC-09; Test Plan / AC-02 and AC-09
EVIDENCE: Design requires passing the command as one SSH argument and explicitly requires testing empty inputs, but defines no expected result for exec -- "". OpenSSH sends a shell request when the command buffer is empty, rather than an exec request. Passing the empty string through can therefore open a shell and consume subsequent stdin instead of executing one supplied command. See [OpenSSH client_session2_setup](https://github.com/openssh/openssh-portable/blob/master/clientloop.c#L2676-L2702).
PROPOSAL: Settle empty-command behavior explicitly, recommending a nonzero preflight refusal before AWS calls. Give the empty-input test a pass condition that excludes an implicit shell.

FINDING: F-04
KIND: factual
SEVERITY: should-fix
WHERE: Design / Interface and authentication, interface block and lines 173-177; AC-08 and AC-12; Test Plan / AC-08 and AC-12
EVIDENCE: The revision addressing R-1 F-07 requires an ASCII alternative and captures in both Unicode and ASCII, but exposes no argument, environment variable or configuration setting that selects ASCII. The interface lists only --json as an output control. The pinned terminal-output standard requires a documented alternative; two implementations could expose incompatible controls while satisfying the current prose.
PROPOSAL: Name and document the ASCII selection control, including its scope and preservation of user data. Use that exact control in the output-mode proof.

FINDING: F-05
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, line 46; Design / Lifetime and failures, artifact table and lines 256-259; AC-10; Test Plan / AC-10
EVIDENCE: The revision addressing R-1 F-02 names downloadable artifacts, but leaves the Homebrew formula's build and publication path unnamed and omits the separate WinGet submission route. ci.yml:286-311 describes the existing external sync-cask path, while lines 408-437 submit manifests through a separate winget job. Building the four packages and inspecting their contents, as AC-10's proof requires, can pass without either CLI package-manager channel being wired. The pinned delivery convention requires affected artifacts and their complete publication paths to be named.
PROPOSAL: Identify the planned formula location and synchronization route, and the CLI manifest's route through WinGet submission. Extend the proof to verify that rendered formula and manifest URLs and checksums reference the standalone CLI artifacts.

### R-3

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / covers; Design / Interface and authentication, lines 138-144 and 199; Design / Lifetime and failures, lines 255-263
EVIDENCE: Coverage remains incomplete after R-2 F-01. SSMConnectKit/Package.swift:173 makes the macOS proxy depend on SSMConnectKit, whose Exports.swift:4-8 supplies its imported modules, but that source directory is absent from covers. SSMConnectKit/Package.resolved also controls dependency revisions and is consumed by the resolved-file builds in packaging/linux/build-packages.sh:67-68 and scripts/release.sh:94. Neither that lockfile nor scripts/release.sh is covered. Changes to these inputs can alter or break the required artifacts without invalidating the feature's review.
PROPOSAL: Cover the remaining package and release inputs. Prefer sufficiently broad package and script paths over another incomplete enumeration.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 54-55; Design / Interface and authentication, line 216; Design / Lifetime and failures, lines 229-236; Acceptance Criteria / AC-06; Test Plan / AC-06
EVIDENCE: Lease invalidation and plugin termination do not establish the promised refusal of a new channel using the key within six seconds. EC2 Instance Connect authorization remains valid for 60 seconds ([SendSSHPublicKey](https://docs.aws.amazon.com/ec2-instance-connect/latest/APIReference/API_SendSSHPublicKey.html)). SSHAccess.swift:45-46 removes private material through explicit cleanup or deinitialization, neither of which runs when its owning process is force-killed. The design specifies no surviving cleanup owner for that key. The proof does not distinguish refusal by the dead lease from refusal when using the remaining key through an independently authorized transport.
PROPOSAL: Decide whether the guarantee covers owned CLI transports or also reuse of the private key. Define the necessary cleanup behavior and make the proof distinguish those cases, documenting the EIC authorization window.

FINDING: F-03
KIND: factual
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 48-61; Scope, lines 120-124; Design / Lifetime and failures, lines 242-263; Acceptance Criteria / AC-07; Test Plan / AC-07
EVIDENCE: The upgrade proof requires preserving settings and an unrelated lease, but does not require that the installed GUI can establish another editor channel afterward. A CLI package could preserve those files while replacing the GUI's proxy with a different build. LeaseOwner.swift:36-37 would then refuse the GUI lease. Existing desktop payloads use fixed runtime locations, including /usr/libexec/ssm-connect in packaging/linux/build-packages.sh:117-118. The proposed packages have no stated runtime-location ownership rule. Candidate regression suites can pass without detecting this installed-version conflict.
PROPOSAL: Define independent ownership of the GUI and CLI runtime files. Extend the native installation, upgrade and rollback proof to keep a different GUI build installed and verify a fresh editor channel after each operation.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Context / Background, lines 89-90; Design / Interface and authentication, lines 211-214; Sources
EVIDENCE: The editor prerequisite citation points to RemoteDevelopmentStateMachine.swift:254-257, while the editor and setup checks are now at 254-257. Sources also omits ssh_config(5), which Design cites for connection-sharing behavior.
PROPOSAL: Refresh the editor prerequisite citation and add ssh_config(5) to Sources with the claim it supports.

### R-4

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Frontmatter / covers; Design / Lifetime and failures, artifact table; Test Plan / AC-07 and AC-10
EVIDENCE: The revision addressing R-3 F-01 broadens package and script coverage but still omits LICENSE and contracts/. packaging/linux/build-packages.sh:102-108 reads contracts/macos-parity.json and runs the parity test during the named package build; lines 122 and 130 copy the root LICENSE into its payloads. packaging/windows/Build-Release.ps1:185 also copies that LICENSE. Changes to these tracked build and verification inputs escape coverage-based review freshness checks, contrary to the pinned feature-document standard.
PROPOSAL: Add LICENSE and contracts/ to covers.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary, lines 38-39; Design / Lifetime and failures, lines 217-230; Acceptance Criteria / AC-06; Test Plan / AC-06
EVIDENCE: The revision addressing R-3 F-02 narrows AC-06 to ending owned transports and explicitly permits reuse of a killed run's remaining private key during the EIC authorization window. The summary still says access ends on owner death within the polling and grace bounds, and Design opens by saying the key remains valid only while the connection is active. These broader statements obscure the limitation now stated immediately afterward.
PROPOSAL: Describe the bound consistently as termination of CLI-owned transports. Include the remaining private-key authorization window in the owner summary.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Design / Interface and authentication, lines 124-127; Design / Lifetime and failures, lines 223-225; Sources
EVIDENCE: This revision introduces citations to [swift-argument-parser](https://github.com/apple/swift-argument-parser) and [SendSSHPublicKey](https://docs.aws.amazon.com/ec2-instance-connect/latest/APIReference/API_SendSSHPublicKey.html), but neither appears in Sources. The pinned feature-document standard requires Sources to list external pages read and the claims they support.
PROPOSAL: Add both sources with their supported claims.

### R-5

NO FINDINGS

### R-6

FINDING: F-01
KIND: factual
SEVERITY: blocking
WHERE: Acceptance Criteria / AC-03; Design / Interface and authentication, lines 146-151; Acceptance Criteria / AC-08; Test Plan / AC-03
EVIDENCE: AC-03 (line 306) says "Expired SSO, ambiguous or invalid profiles, a pending or unavailable attached profile file, unavailable dependencies and denied AWS authorization produce actionable nonzero failures". Design says something different at lines 148-151: "an unapplied change or an unavailable file does not change the target: the CLI connects with the applied profile, never applies the change, and warns on stderr". The AC-03 Test Plan row agrees with Design: "verify `--profile` connects with the applied selector and warns ... and an unavailable file warns without changing the target". So an implementation that follows Design and the Test Plan connects successfully and fails AC-03, and an implementation that meets AC-03 contradicts Design. This revision introduced the contradiction (diff since 158d738 adds "a pending or unavailable attached profile file," to AC-03).
PROPOSAL: Take the attached-file case out of AC-03's list of nonzero failures. State it as its own outcome instead, for example that `--profile` connects with the applied profile and warns on stderr when its attached file has a pending change or is unavailable.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Context / Owner summary, lines 50-51; Scope, lines 115-116; Design / Interface and authentication, lines 208-214; Acceptance Criteria / AC-03 and AC-07; Test Plan / AC-03 and AC-07
EVIDENCE: Scope makes one exception to unchanged GUI behavior: "the shared SSO cache reader picks the matching token with the latest expiry instead of the first in directory order". Design says "the shared reader changes to this rule, so the app and editor proxy gain the same choice". The current reader returns the first match (SSOCacheReader.swift:77-91), and `update()` also goes through `matchingFile`, so the change also moves where the app's refresh and sign-in writes land. Only the CLI checks this rule: the AC-03 row says "Seed an older matching cache file beside a newer AWS CLI session-name file; verify the newer token is used". No criterion or proof covers the app or editor proxy. An implementation that picks the latest expiry only inside the CLI would pass every row while the owner summary's statement "all entry points use the one with the latest expiry" is false. Nothing checks the intended change to GUI behavior either.
PROPOSAL: Choose one. Either state the shared-reader change as an end state, for example in AC-03 or AC-07, and prove it through the shared reader with the app and editor proxy paths, including which file a refresh writes back to. Or confine the rule to the CLI and remove the claims about the app and editor proxy.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary, lines 57-59
EVIDENCE: The summary reports an observed result: "Swift 6.4.2 runs on the tooling server through the project's Linux build images, and the existing test suite passes there". It cites no command or output. The pinned standard requires Context claims to cite "a `file:line`, or a command and its output". The images exist (`docker images` lists `swift:6.4.2-noble` and `ssm-connect-swift:6.4.2-fedora43`; packaging/linux/build-packages.sh:72-75), but nothing in the document records the test run.
PROPOSAL: Cite the command that ran the suite, for example `scripts/linux/test-in-containers.sh`, with the commit and the observed result. Otherwise describe the claim as unverified.

### R-7

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 146-153; Acceptance Criteria / AC-03, AC-08 and AC-13; Test Plan / AC-03 and AC-13
EVIDENCE: AC-13 covers only an attached file that "has an unapplied change or is unavailable". In that case `--profile` connects with the applied profile and warns. AC-03 says "ambiguous or invalid profiles ... produce actionable nonzero failures", and its Test Plan row seeds "malformed files" and asserts "nonzero results". Design says "Ambiguous or invalid selections fail without contacting AWS". The document never says which rule covers an attached file that is still readable but has become malformed or fails validation, or whose document identity has changed. The app treats all of these cases like an unavailable file. ProfileStore.swift:307-316 records "Profile file unavailable or invalid ... Existing access was retained" when the read or validation fails, and also when `current.document.id` no longer matches. README.md:137 says "A missing, invalid or read-only source keeps the last good profile". So one implementer could fail nonzero under AC-03 while another warns and connects under AC-13. No proof row covers a malformed attached file or one whose identity changed. The R-6 F-01 revision introduced AC-13 and left this boundary open.
PROPOSAL: Say in Design and AC-13 that an attached file that is invalid, malformed or has a changed document identity is handled like an unavailable one: warn and connect with the applied profile, as the app does. Limit AC-03's "invalid profiles" to `--profile-file` and to local profiles that cannot be applied. Add a malformed attached file and an attached file with a changed identity to the AC-13 proof.

FINDING: F-02
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary, lines 29-62
EVIDENCE: The pinned standard says the summary must "Explain material changes since the last accepted scope". The diff from the accepted commit 158d738 adds several outcomes the owner would be re-accepting: AC-13's attached-file behavior, where `--profile` uses the applied profile and warns, and `--profile-file` uses the current file; the CLI-only rule of using the latest-expiry SSO cache entry; known-hosts trust limited to the CLI's own file; and AC-10's split between proof from a preview prerelease and proof from the first default-branch release. The summary names ambiguous-instance refusal and owner death during startup. For the rest it says only "raised gaps that this revision closes", so the owner cannot see from the summary what changed.
PROPOSAL: Add one or two sentences to the summary listing these changes, especially the attached-file behavior and the CLI-only SSO cache selection.

### R-8

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 199-207; Design / Lifetime and failures, lines 270-271; Acceptance Criteria / AC-02 and AC-03; Test Plan / AC-02 and AC-03
EVIDENCE: The document defines the exit code of `exec` only for OpenSSH's own result ("OpenSSH returns the remote exit status or 255 on transport failure", line 199). CLI-generated failures only "return nonzero" (line 270), and so do refusals that happen before dispatch, such as expired SSO, an ambiguous profile, an empty command or a stopped workstation (AC-03, AC-11). The unknown-outcome case after a transport drop is also only "nonzero" (Test Plan AC-02). One implementer could exit 1 on an SSO refusal and another 255. With exit 1, an agent cannot tell "the command never ran" from "the remote command ran and returned 1" without parsing stderr. That is the exact retry-safety decision the document leaves to the caller (lines 204-206). No proof row checks the exit code of a CLI-generated failure.
PROPOSAL: Define the exit codes for CLI-generated failures. For example, use 255 for every CLI failure before or during transport, so that only 0 to 254 can come from a remote command, or document a separate reserved code for failures before dispatch. Assert those codes in the AC-02 and AC-03 rows.

FINDING: F-02
KIND: factual
SEVERITY: should-fix
WHERE: Design / Lifetime and failures, artifact table macOS row and line 302; Acceptance Criteria / AC-10; Test Plan / AC-10
EVIDENCE: The design says "An `ssm-connect-cli` formula in `vhco-pro/homebrew-tap` is bumped from the latest release by that tap's sync job, alongside the cask." The tap's only ssm-connect workflow at its current default branch (`gh api repos/vhco-pro/homebrew-tap/contents/.github/workflows/sync-cask.yml`) bumps only `Casks/ssm-connect.rb`. It runs `exit 0` when the release version already equals the cask version, and under `set -euo pipefail` it downloads `SSMConnect-${VERSION}.zip`. The design therefore needs a change in another repository. A feature branch here cannot deliver that change, and `covers` cannot track it. The document does not say who makes it or when. Adding the formula to the same job without more design has two effects. A formula added after the cask is current is never bumped because of the early exit. A release whose CLI ZIP is missing fails the job and also blocks the cask, which contradicts ci.yml:13 ("a failed platform leaves its asset missing without blocking the others"). `mark-latest` selects only `^SSMConnect-.*\.zip$` (scripts/release/release-assets.sh:27), so the latest release can lack the CLI ZIP.
PROPOSAL: State that the formula and its sync are a separate change in `vhco-pro/homebrew-tap`, with its owner and its order relative to the first release. Specify that the formula is synced independently of the cask, so that a missing CLI ZIP or an already-current cask neither blocks nor skips either one.

FINDING: F-03
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 213-220; Acceptance Criteria / AC-03; Test Plan / AC-03
EVIDENCE: The AC-03 row says "Seed an older matching cache file beside a newer AWS CLI session-name file; verify the newer token is used". The existing reader returns the first match in directory order (SSOCacheReader.swift:77-91), and that order depends on the file system. If the newer file happens to come first, a CLI that still uses the first match passes. The design also says "A silent refresh writes back to the file the CLI read" (line 220). However, `SSOCacheReader.update` picks its target through the same first-match `matchingFile` (SSOCacheReader.swift:42-50). An implementation that reuses it would write to a different file, and no row checks the write target. R-6 F-02 asked for the write-back target to be proven.
PROPOSAL: Run the latest-expiry case with both relative directory orders, or with names that force the older file first. Add a refreshable older-first and newer-second case that asserts the refreshed token is written to the file that was read and that the other file is unchanged.

FINDING: F-04
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 176-181; Acceptance Criteria / AC-12; Test Plan / AC-03 and AC-12
EVIDENCE: The document says "A missing or unreadable local store is reported explicitly". It does not say whether `profiles` and `profiles --json` then exit nonzero, or exit zero with `{"schema_version":1,"profiles":[]}` and a stderr notice. A missing store is the default state on the motivating host, a Linux tooling server with no GUI (Context / Background), so scripted agents will hit this path first. The pinned terminal-output standard requires an empty result to be kept distinct from work that did not run. Two implementers could ship incompatible JSON contracts. The AC-12 row captures "empty outcomes" but defines no expected exit code or JSON body for a missing or unreadable store.
PROPOSAL: Specify the exit code and stdout for `profiles` and `profiles --json` when the store is missing and when it is unreadable, kept distinct from an empty store. Assert each case in the AC-12 row.

FINDING: F-05
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria / AC-08
EVIDENCE: The R-7 revision widened Design (lines 152-157) and AC-13 to cover an attached file that is "unavailable, malformed, invalid or has a changed document identity". AC-08 still requires documentation only of "attached profile files with unapplied or unavailable changes".
PROPOSAL: Align AC-08's wording with AC-13 so that help covers malformed, invalid and changed-identity attached files.

### R-9

FINDING: F-01
KIND: judgement
SEVERITY: should-fix
WHERE: Test Plan / AC-03 (line 344); Acceptance Criteria / AC-03 (line 326); Design / Interface and authentication, lines 205-209 and 228; Design / Lifetime and failures, lines 277-278; Test Plan / AC-02 (line 343)
EVIDENCE: The R-8 F-01 revision changed AC-03 to "produce actionable failures, exiting 255 from `shell` and `exec`". The AC-03 Test Plan row still asserts only "nonzero results" for missing dependencies, denied authorization, duplicate names, an unknown profile, a malformed `--profile-file` and an unloadable local profile. The AC-02 row asserts exit 255 only for "a usage error, an empty command, expired SSO, an ambiguous profile and a stopped workstation". Suppose an implementation exits 1 on denied AWS authorization, a missing Session Manager plugin, an unknown profile or an invalid `--profile-file`. It passes every row, yet it breaks the Design's promise that "an exit other than 255 means the command ran". That promise is the retry-safety signal that R-8 F-01 asked for.
PROPOSAL: In the AC-03 row, replace "nonzero results" with exit 255 from `shell` and `exec` for every listed failure case. Alternatively, extend the AC-02 row's 255 list to cover missing dependencies, denied authorization, an unknown profile, an invalid `--profile-file` and an unloadable local profile.

FINDING: F-02
KIND: judgement
SEVERITY: should-fix
WHERE: Design / Interface and authentication, lines 205-209; Design / Lifetime and failures, lines 275-278; Acceptance Criteria / AC-02 and AC-06; Test Plan / AC-02 and AC-06
EVIDENCE: Design says `shell` and `exec` "exit 255 for every failure the CLI generates" and lists usage errors, pre-AWS refusals, SSO, AWS and resolution failures, a stopped workstation and an unknown outcome. It concludes that "Exit codes 0 to 254 therefore only ever come from the remote command, and an exit other than 255 means the command ran". Cancellation is not on the list. AC-06 requires the CLI to close owned processes and remove its own material when cancelled, so the CLI must catch SIGINT, SIGTERM or Windows Ctrl-C and then choose its own exit code. Some implementers will pick the conventional 130 or 143, and others will pick 255. An agent that hits its timeout and cancels `exec` before dispatch would then see 130 or 143, and the document says that means the command ran. No proof row checks the exit code of a cancelled invocation.
PROPOSAL: State the exit code for a cancelled `shell` or `exec`, before and after dispatch, in a way that keeps the 0 to 254 guarantee. For example, use 255 for any cancellation the CLI handles. Assert it in the AC-02 or AC-06 row.

FINDING: F-03
KIND: factual
SEVERITY: nit
WHERE: Design / Interface and authentication, lines 132-136 and 205-209; Test Plan / AC-02
EVIDENCE: Design requires swift-argument-parser for parsing and validation. That library's default exit for a validation or usage error is `ExitCode.validationFailure` (64, EX_USAGE), not 255 or 1. The document requires 255 for `shell` and `exec` usage errors and 1 for `profiles` failures, but does not say the parser's default must be overridden. It also leaves the exit code undefined for errors that belong to no subcommand, such as no subcommand, an unknown subcommand, or a bad global `--ascii` placement.
PROPOSAL: Note that the CLI maps parser errors to the documented codes instead of the library default. Name the exit code for top-level usage errors.

FINDING: F-04
KIND: factual
SEVERITY: nit
WHERE: Context / Owner summary, lines 47-48 and 62-67
EVIDENCE: The pinned standard requires the summary to "Explain material changes since the last accepted scope". This revision makes three changes the summary does not mention:
- Every CLI-generated failure from `shell` and `exec` now exits 255. The summary says only "The CLI keeps OpenSSH's exit-status behavior, including the ambiguity of exit code 255".
- `profiles` now has a contract that separates a missing store (exit 0, empty list) from an unreadable one (exit 1).
- The implementer must open a separate PR in `vhco-pro/homebrew-tap`, and it must be merged before the first release (lines 306-312).

The summary's last line still says acceptance authorizes "implementation on a feature branch, not release, merge", so the owner cannot see from it that a change in another repository is part of the work.
PROPOSAL: Add these three changes to the summary's "Since that acceptance" list. Make clear that the tap PR is in another repository and needs the owner's merge.

### R-10

FINDING: F-01
KIND: factual
SEVERITY: nit
WHERE: Acceptance Criteria / AC-02 (line 333); Design / Interface and authentication, lines 210-217; Context / Owner summary, lines 67-68; Test Plan / AC-02 (line 351)
EVIDENCE: The R-9 F-02 revision made Design say that `shell` and `exec` exit 255 for "cancellation by SIGINT, SIGTERM or Windows Ctrl-C before or after dispatch" (lines 213-214). The summary says "Every failure or cancellation of `shell` and `exec` exits 255" (line 67), and the AC-02 row checks "cancellation by SIGINT or SIGTERM (Ctrl-C on Windows) before and after dispatch each exit 255". AC-02 itself still says only "with every CLI-generated failure exiting 255". A cancellation the caller requests is not plainly a failure, so the criterion is narrower than the guarantee that Design and the proof row enforce.
PROPOSAL: Change AC-02 to "with every CLI-generated failure or cancellation exiting 255" so the criterion matches Design and its proof row.

## Sources

- [Remote VS Code specification](https://github.com/vhco-pro/ssm-connect/blob/cbd7afed5a45c9b836d08370ba6e8ae377b7ca4e/docs/specs/remote-vscode.spec.md): existing lease ownership, SSM transport and replacement boundaries.
- [OpenSSH ssh(1)](https://man.openbsd.org/ssh.1#EXIT_STATUS): command execution and the 255 exit-status ambiguity.
- [OpenSSH ssh_config(5)](https://man.openbsd.org/ssh_config.5#ControlMaster): connection sharing that the CLI disables.
- [swift-argument-parser](https://github.com/apple/swift-argument-parser): the cross-platform Swift command parser the CLI uses, with subcommands, validation and help.
- [EC2 Instance Connect SendSSHPublicKey](https://docs.aws.amazon.com/ec2-instance-connect/latest/APIReference/API_SendSSHPublicKey.html): a pushed public key stays usable for 60 seconds.
