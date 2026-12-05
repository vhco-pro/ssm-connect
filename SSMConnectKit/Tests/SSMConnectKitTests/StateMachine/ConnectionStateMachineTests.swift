import Foundation
import SSMConnectAWSClient
import Testing
@testable import SSMConnectKit

@Suite("ConnectionStateMachine")
@MainActor
struct ConnectionStateMachineTests {

    // MARK: Builders

    /// Build a state machine wired entirely from mocks. Reconnect backoff is a no-op so
    /// auto-reconnect tests don't wait; stage timeouts keep their real (long) budgets.
    private func makeMachine(
        auth: MockAuthProvider = MockAuthProvider(),
        ec2: EC2Providing = MockEC2Service(),
        ssm: MockSSMService = MockSSMService(),
        tunnel: TunnelProvider = MockTunnelProvider(),
        secrets: MockSecretsService = MockSecretsService(),
        dcv: MockDCVLauncher = MockDCVLauncher(),
        readiness: WorkstationReadinessProbing = StubReadinessProbe(),
        tunnelListener: TunnelListenerProbing = StubTunnelListenerProbe(),
        instanceIds: InstanceIdPersisting = MockInstanceIdStore(),
        clipboard: ClipboardManager = ClipboardManager(pasteboard: FakePasteboard(), autoClearAfter: nil),
        notifier: Notifying = MockNotifier(),
        profile: ConnectionProfile = .example,
        settings: AppSettings = .default,
        reconnectNotificationDelay: Duration? = nil,
        reconnectSleep: @escaping @Sendable (Duration) async throws -> Void = { _ in },
        isExpired: @escaping @Sendable (Error) -> Bool = ConnectionStateMachine.defaultExpiredCredentialsCheck
    ) -> ConnectionStateMachine {
        ConnectionStateMachine(
            authProvider: auth,
            ec2: ec2,
            ssm: ssm,
            tunnel: tunnel,
            secrets: secrets,
            dcv: dcv,
            readiness: readiness,
            tunnelListener: tunnelListener,
            instanceIds: instanceIds,
            clipboard: clipboard,
            notifier: notifier,
            profile: profile,
            settings: settings,
            isExpiredCredentials: isExpired,
            maxReconnectAttempts: 3,
            reconnectBackoff: .zero,
            reconnectNotificationDelay: reconnectNotificationDelay,
            reconnectSleep: reconnectSleep
        )
    }

    private func runningEC2(id: String = "i-running") -> MockEC2Service {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(id: id, state: .running))
        return ec2
    }

    /// Polls until `condition` is true or the deadline elapses. The deadline is generous because
    /// hosted runners run the whole suite in parallel under load; a sleep, not a yield, leaves the
    /// main actor to the work being waited for.
    private func waitUntil(_ timeout: Duration = .seconds(10), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: Happy path

    @Test("warm start: a running instance connects, fetches the secret, copies it, launches DCV")
    func warmStartHappyPath() async {
        let ec2 = runningEC2(id: "i-warm")
        let secrets = MockSecretsService(); secrets.result = .success("s3cr3t")
        let dcv = MockDCVLauncher()
        let pb = FakePasteboard()
        let machine = makeMachine(
            ec2: ec2,
            secrets: secrets,
            dcv: dcv,
            clipboard: ClipboardManager(pasteboard: pb, autoClearAfter: nil)
        )

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(machine.instanceId == "i-warm")
        #expect(machine.tunnelPID == 4242)
        #expect(machine.localPort == ConnectionProfile.template.localPort)
        #expect(machine.password == "s3cr3t")
        #expect(pb.currentString() == "s3cr3t")
        #expect(dcv.launchCount == 1)
        #expect(dcv.lastConnectionFile?.password == "s3cr3t")
        #expect(ec2.startCount == 0)
        #expect(ec2.pollCount == 0)
        #expect(machine.warningMessage == nil)
    }

    @Test("Disabling automatic DCV opening connects without a desktop or password", arguments: [ConnectMode.singleUser, .multiUser])
    func tunnelOnlyDoesNotOpenDCV(mode: ConnectMode) async {
        var profile = ConnectionProfile.example
        profile.connectAction = .tunnelOnly
        profile.connectMode = mode
        let secrets = MockSecretsService()
        let dcv = MockDCVLauncher()
        let readiness = StubReadinessProbe(ready: false)
        let listener = StubTunnelListenerProbe()
        let machine = makeMachine(ec2: runningEC2(), secrets: secrets, dcv: dcv,
                                  readiness: readiness, tunnelListener: listener, profile: profile)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(machine.tunnelPID == 4242)
        #expect(readiness.calls == 0)
        #expect(listener.calls == 1)
        #expect(secrets.fetchCount == 0)
        #expect(dcv.launchCount == 0)
        #expect(machine.password == nil)
        #expect(machine.warningMessage == nil)

        machine.reconnect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(readiness.calls == 0)
        #expect(listener.calls == 2)
        #expect(secrets.fetchCount == 0)
        #expect(dcv.launchCount == 0)
    }

    @Test("Tunnel-only connections still refuse a missing local listener")
    func tunnelOnlyRequiresListener() async {
        var profile = ConnectionProfile.example
        profile.connectAction = .tunnelOnly
        let readiness = StubReadinessProbe()
        let listener = StubTunnelListenerProbe(listening: false)
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv, readiness: readiness,
                                  tunnelListener: listener, profile: profile)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(readiness.calls == 0)
        #expect(listener.calls > 0)
        #expect(dcv.launchCount == 0)
    }

    // MARK: Auto-start (F-07)

    @Test("cold start: a stopped instance is auto-started before tunneling")
    func coldStartAutoStarts() async {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(id: "i-cold", state: .stopped))
        ec2.pollResult = .success(.stub(id: "i-cold", state: .running))
        let machine = makeMachine(ec2: ec2)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(ec2.startCount == 1)
        #expect(ec2.lastStartedInstanceId == "i-cold")
        #expect(ec2.pollCount == 1)
    }

    @Test("auto-start is skipped when the instance is already running")
    func runningInstanceSkipsStart() async {
        let ec2 = runningEC2()
        let machine = makeMachine(ec2: ec2)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(ec2.startCount == 0)
        #expect(ec2.pollCount == 0)
    }

    // MARK: Resolve errors

    @Test("a terminated instance ends in error without attempting a start")
    func terminatedInstanceErrors() async {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .terminated))
        let machine = makeMachine(ec2: ec2)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(ec2.startCount == 0)
        #expect(machine.errorMessage != nil)
    }

    @Test("a resolve failure surfaces an error state")
    func resolveFailureErrors() async {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .failure(EC2Error.noMatchingInstance(tagKey: "Name", tagValue: "x"))
        let machine = makeMachine(ec2: ec2)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(machine.errorMessage != nil)
    }

    // MARK: Region pre-flight guard + error legibility (bug-invalid-region-connect-failure)

    private func profile(resourceRegion: String? = nil, ssoRegion: String? = nil) -> ConnectionProfile {
        var p = ConnectionProfile.example
        if let resourceRegion { p.resourceRegion = resourceRegion }
        if let ssoRegion { p.ssoRegion = ssoRegion }
        return p
    }

    // Verifies: Fix opaque region-failure on Connect, Criterion: a region the AWS client cannot
    // resolve produces a user-facing message containing "Invalid region", NOT a bridged
    // "… error N" string. The SDK raised this as Smithy's ClientError.invalidValue; SSM
    // Connect's client raises AWSEndpoints.ResolveError.
    @Test("an AWS client region error surfaced from a seam is unwrapped to its message, not 'error 0'")
    func invalidRegionErrorIsUnwrapped() async {
        // Valid regions so the pre-flight guard passes; the client's error is injected at the
        // first seam to exercise the error text on the real failure path.
        let ec2 = MockEC2Service()
        ec2.resolveResult = .failure(AWSEndpoints.ResolveError.invalidRegion("xx"))
        let machine = makeMachine(ec2: ec2, profile: .example)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(machine.errorMessage == "Invalid region: xx")
        #expect(machine.errorMessage?.contains("Invalid region") == true)
        #expect(machine.errorMessage?.contains("error 0") == false)
        #expect(machine.errorMessage?.contains("ResolveError") == false)
    }

    // Verifies #20: an AWS service error the app has no type for must render as its message,
    // type and status, never as a bridged "(… error 1.)".
    @Test("an unmodeled AWS service error is unwrapped to its message, not 'error 1'")
    func unknownAWSServiceErrorIsUnwrapped() async {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .failure(unmodeledAWSServiceError(
            typeName: "ForbiddenException",
            message: "No access",
            statusCode: .forbidden
        ))
        let machine = makeMachine(ec2: ec2, profile: .example)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(machine.errorMessage == "No access (ForbiddenException, HTTP 403)")
        #expect(machine.errorMessage?.contains("error 1") == false)
        #expect(machine.errorMessage?.contains("UnknownAWSHTTPServiceError") == false)
    }

    @Test("an unmodeled AWS service error with no message still names its type and status")
    func unknownAWSServiceErrorWithoutMessage() async {
        let ec2 = MockEC2Service()
        ec2.resolveResult = .failure(unmodeledAWSServiceError(
            typeName: "ThrottlingException",
            message: nil,
            statusCode: .badRequest
        ))
        let machine = makeMachine(ec2: ec2, profile: .example)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(machine.errorMessage == "AWS returned a ThrottlingException.")
        #expect(machine.errorMessage?.contains("error 1") == false)
    }

    // MARK: DCV is best-effort (F-16)

    @Test("a missing DCV Viewer keeps the tunnel up with a warning")
    func missingDCVKeepsTunnel() async {
        let dcv = MockDCVLauncher(); dcv.installed = false
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(dcv.launchCount == 0)
        #expect(machine.warningMessage != nil)
    }

    @Test("a DCV launch failure keeps the tunnel up with a warning")
    func dcvLaunchFailureKeepsTunnel() async {
        let dcv = MockDCVLauncher(); dcv.launchError = DCVError.launchFailed(reason: "boom")
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(machine.warningMessage != nil)
    }

    // MARK: Readiness gating + reconnect safety (#9, RVL-1..RVL-6)

    @Test("AC-1: an unready DCV server fails retryably and never launches the viewer")
    func unreadyServerFailsWithoutLaunch() async {
        let probe = StubReadinessProbe(ready: false) // never answers within budget
        let tunnel = RecordingTunnelProvider(handles: [])
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), tunnel: tunnel, dcv: dcv, readiness: probe)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(dcv.launchCount == 0) // RVL-1: never launched into a dead endpoint
        #expect(machine.errorMessage?.contains("DCV server didn't become ready") == true)
        #expect(tunnel.startCount == 3) // RVL-5: 1 + 2 retries
    }

    @Test("AC-2: when the endpoint never answers AND nothing is listening, the error is tunnelNotEstablished")
    func tunnelNotListeningFailsDistinctly() async {
        // Readiness fails (server never answers) and the TCP classifier finds nothing listening →
        // the distinct tunnelNotEstablished message (#9, RVL-3). The TCP probe runs only on the
        // failure path, so it can never false-block a healthy tunnel.
        let listener = StubTunnelListenerProbe(listening: false)
        let probe = StubReadinessProbe(ready: false)
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv, readiness: probe, tunnelListener: listener)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .error)
        #expect(machine.errorMessage?.contains("isn't listening") == true) // RVL-3 distinct error
        #expect(listener.calls >= 1) // classification ran on the failure path
        #expect(dcv.launchCount == 0)
    }

    @Test("AC-2b: a healthy tunnel is never blocked by the listener check (no false negative)")
    func healthyTunnelNotBlockedByListenerCheck() async {
        // Even if the TCP listener probe would say "not listening", a successful readiness probe
        // connects and launches — the listener check must not run on the success path. This is the
        // regression guard for the v0.3.0 false-block.
        let listener = StubTunnelListenerProbe(listening: false)
        let probe = StubReadinessProbe(ready: true)
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv, readiness: probe, tunnelListener: listener)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(dcv.launchCount == 1)
        #expect(listener.calls == 0) // never consulted on the happy path
    }

    @Test("AC-4: a transient readiness miss re-establishes once and then connects")
    func transientReadinessMissRetriesThenConnects() async {
        let probe = StubReadinessProbe(sequence: [false, true]) // miss, then ready
        let tunnel = RecordingTunnelProvider(handles: [])
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), tunnel: tunnel, dcv: dcv, readiness: probe)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(tunnel.startCount == 2) // RVL-5: one re-establish
        #expect(dcv.launchCount == 1)
    }

    @Test("AC-3: a changed instance-id resets stale state and is recorded")
    func instanceReplacementResetsAndRecords() async {
        let profile = ConnectionProfile.example
        let store = MockInstanceIdStore(seed: [profile.id: "i-old"])
        let ec2 = runningEC2(id: "i-new")
        let machine = makeMachine(ec2: ec2, instanceIds: store, profile: profile)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(machine.log.entries.contains { $0.message.contains("instance changed") })
        #expect(store.lastInstanceId(forProfile: profile.id) == "i-new")
    }

    @Test("AC-3: an unchanged instance-id does not log a replacement")
    func sameInstanceNoReplacementLog() async {
        let profile = ConnectionProfile.example
        let store = MockInstanceIdStore(seed: [profile.id: "i-same"])
        let ec2 = runningEC2(id: "i-same")
        let machine = makeMachine(ec2: ec2, instanceIds: store, profile: profile)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(!machine.log.entries.contains { $0.message.contains("instance changed") })
    }

    @Test("AC-5: readiness errors carry specific messages and the menu offers Retry")
    func readinessErrorsAreSpecificAndRetryable() async {
        #expect(DCVReadinessError.tunnelNotEstablished(port: 8443).errorDescription?.contains("8443") == true)
        #expect(DCVReadinessError.dcvServerNotReady(port: 8443).errorDescription?.contains("didn't become ready") == true)

        let machine = makeMachine(ec2: runningEC2(), readiness: StubReadinessProbe(ready: false))
        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .error)
        #expect(machine.actionTitle == "Retry Connect")
        #expect(machine.actionEnabled)
    }

    // MARK: SSO expiry recovery (F-17)

    @Test("an expired-credentials error triggers a single re-auth and then succeeds")
    func expiredCredentialsReauthRetries() async {
        let ec2 = SequencedEC2Service(resolveResults: [
            .failure(StubExpiredError()),
            .success(.stub(id: "i-reauth", state: .running)),
        ])
        let auth = MockAuthProvider()
        let machine = makeMachine(auth: auth, ec2: ec2, isExpired: { $0 is StubExpiredError })

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(machine.instanceId == "i-reauth")
        // One initial sign-in + one re-auth during the expired resolve.
        #expect(auth.authenticateCallCount == 2)
        #expect(ec2.resolveCount == 2)
    }

    // MARK: Auto-reconnect (F-13)

    @Test("an unexpected tunnel drop auto-reconnects")
    func tunnelDropAutoReconnects() async {
        let first = MockTunnelHandle()
        let second = MockTunnelHandle()
        let provider = RecordingTunnelProvider(handles: [first, second])
        let machine = makeMachine(ec2: runningEC2(), tunnel: provider)

        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)
        #expect(provider.startCount == 1)

        first.simulateDrop(code: 1, stderr: "broken pipe")
        await waitUntil { provider.startCount == 2 && machine.state == .connected }

        #expect(provider.startCount == 2)
        #expect(machine.state == .connected)
    }

    @Test("A quick automatic reconnect stays quiet with delayed notifications")
    func quickReconnectIsQuiet() async {
        let first = MockTunnelHandle()
        let provider = RecordingTunnelProvider(handles: [first, MockTunnelHandle()])
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: runningEC2(), tunnel: provider, notifier: notifier,
                                  reconnectNotificationDelay: .seconds(30))
        machine.connect()
        await machine.awaitInFlightTask()
        first.simulateDrop(code: 1, stderr: "broken pipe")
        await waitUntil { machine.log.entries.contains { $0.message == "Reconnected after 1 attempt(s)." } }
        #expect(provider.startCount == 2)
        #expect(machine.state == .connected)
        #expect(notifier.events == [.connected])
    }

    @Test("An overdue reconnect warns, then reports recovery")
    func overdueReconnectIsReported() async {
        let first = MockTunnelHandle()
        let provider = RecordingTunnelProvider(handles: [first, MockTunnelHandle()])
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: runningEC2(), tunnel: provider, notifier: notifier,
                                  reconnectNotificationDelay: .zero, reconnectSleep: { _ in
            while !notifier.events.contains(.reconnecting) { try await Task.sleep(for: .milliseconds(5)) }
        })
        machine.connect()
        await machine.awaitInFlightTask()
        first.simulateDrop(code: 1, stderr: "broken pipe")
        await waitUntil { notifier.events.count >= 3 }
        #expect(notifier.events == [.connected, .reconnecting, .connected])
        machine.disconnect()
        await machine.awaitInFlightTask()
    }

    @Test("A desktop drop without auto-reconnect is reported immediately with delayed notifications")
    func unrecoveredDropIsReported() async {
        let first = MockTunnelHandle()
        let provider = RecordingTunnelProvider(handles: [first])
        let notifier = MockNotifier()
        let settings = AppSettings(autoConnect: false, autoReconnect: false, clipboardAutoClearSeconds: 30)
        let machine = makeMachine(ec2: runningEC2(), tunnel: provider, notifier: notifier, settings: settings,
                                  reconnectNotificationDelay: .seconds(30))
        machine.connect()
        await machine.awaitInFlightTask()
        first.simulateDrop(code: 1, stderr: "broken pipe")
        await waitUntil { notifier.events.count >= 2 }
        #expect(machine.state == .error)
        #expect(notifier.events == [.connected, .reconnectFailed])
    }

    @Test("a tunnel drop with auto-reconnect disabled ends in error")
    func tunnelDropNoReconnectErrors() async {
        let first = MockTunnelHandle()
        let provider = RecordingTunnelProvider(handles: [first])
        let machine = makeMachine(
            ec2: runningEC2(),
            tunnel: provider,
            settings: AppSettings(autoConnect: false, autoReconnect: false, clipboardAutoClearSeconds: 30)
        )

        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)

        first.simulateDrop(code: 2, stderr: "")
        await waitUntil { machine.state == .error }

        #expect(machine.state == .error)
        #expect(provider.startCount == 1)
    }

    // MARK: System wake (zombie-tunnel recovery, F-13)

    @Test("wake from sleep with a dead tunnel ends it, reconnects and re-launches DCV")
    func wakeDeadTunnelReconnects() async throws {
        // Gate-ready on the initial connect, dead at the wake health-check (triggers reconnect),
        // ready again on the reconnect's launch gate. (The readiness gate is now fatal — #9 RVL-1.)
        let probe = StubReadinessProbe(sequence: [true, false, true])
        let tunnel = RecordingTunnelProvider(handles: [MockTunnelHandle(), MockTunnelHandle()])
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), tunnel: tunnel, dcv: dcv, readiness: probe)

        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)
        #expect(tunnel.startCount == 1)
        #expect(dcv.launchCount == 1)

        let original = try #require(tunnel.issuedHandles.first)
        await machine.handleSystemWake()
        await machine.awaitInFlightTask()
        await waitUntil { tunnel.startCount == 2 }

        #expect(original.terminateCount == 1) // the dead tunnel's plugin ended (T81)
        #expect(tunnel.startCount == 2)       // re-established the tunnel
        #expect(dcv.launchCount == 2)         // re-staged DCV automatically
        #expect(machine.state == .connected)
    }

    @Test("wake from sleep with a healthy tunnel does nothing")
    func wakeHealthyTunnelNoop() async {
        let probe = StubReadinessProbe(ready: true)
        let tunnel = RecordingTunnelProvider(handles: [MockTunnelHandle()])
        let machine = makeMachine(ec2: runningEC2(), tunnel: tunnel, readiness: probe)

        machine.connect()
        await machine.awaitInFlightTask()
        #expect(tunnel.startCount == 1)

        await machine.handleSystemWake()
        #expect(tunnel.startCount == 1)
        #expect(machine.state == .connected)
    }

    // MARK: macOS teardown paths (T81, AC-18)

    /// Built through the designated init with a recording platform, never `WorkflowPlatform.macOS`,
    /// whose real SIGTERM would reach whatever process holds the mock's PID.
    private func recordingMachine(_ termination: RecordingTermination, quit: AppQuitHandler? = nil,
                                  auth: AuthProviding = MockAuthProvider(), tunnel: TunnelProvider,
                                  readiness: WorkstationReadinessProbing = StubReadinessProbe(),
                                  profile: ConnectionProfile = .example,
                                  ec2: MockEC2Service? = nil) -> ConnectionStateMachine {
        ConnectionStateMachine(platform: termination.platform, authProvider: auth, ec2: ec2 ?? runningEC2(),
            ssm: MockSSMService(), tunnel: tunnel, secrets: MockSecretsService(), dcv: MockDCVLauncher(),
            readiness: readiness, tunnelListener: StubTunnelListenerProbe(), instanceIds: MockInstanceIdStore(),
            clipboard: ClipboardManager(pasteboard: FakePasteboard(), autoClearAfter: nil), log: ConnectionLog(),
            notifier: MockNotifier(), profile: profile, reconnectBackoff: .zero, reconnectSleep: { _ in }, quit: quit ?? AppQuitHandler())
    }

    @Test("Quitting the app ends the connected desktop's plugin process")
    func quitEndsDesktopPlugin() async throws {
        let termination = RecordingTermination()
        let quit = AppQuitHandler()
        let tunnel = RecordingTunnelProvider(handles: [MockTunnelHandle()])
        let machine = recordingMachine(termination, quit: quit, tunnel: tunnel)
        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)
        let pid = try #require(tunnel.issuedHandles.first?.processIdentifier)
        quit.runShutdown()
        #expect(termination.pids == [pid])
    }

    @Test("A profile change during a connect, macOS's only desktop cancel, ends the tunnel that connect started")
    func profileChangeDuringConnectEndsTunnel() async throws {
        let held = HeldReadinessProbe()
        let tunnel = RecordingTunnelProvider(handles: [MockTunnelHandle()])
        let termination = RecordingTermination()
        // One profile value for both: the session cancels work for any other profile.
        let profile = ConnectionProfile.example
        let session = AuthorizationSession(platform: termination.platform, profile: profile, provider: SignedInAuthProvider())
        // A lookup slower than a short deadline, as on a loaded hosted runner.
        let ec2 = runningEC2()
        ec2.resolveDelay = .milliseconds(2500)
        let machine = recordingMachine(termination, auth: session, tunnel: tunnel, readiness: held, profile: profile, ec2: ec2)
        machine.connect()
        await waitUntil { tunnel.startCount == 1 }
        let started = try #require(tunnel.issuedHandles.first)
        #expect(machine.state != .connected)
        var other = profile
        other.id = UUID()
        other.name = "Other"
        machine.apply(profile: other, settings: .default)
        await machine.awaitInFlightTask()
        await waitUntil { machine.state == .disconnected }
        held.release()
        #expect(machine.state == .disconnected)
        #expect(started.terminateCount == 1)
    }

    // MARK: Disconnect / stop

    @Test("disconnect tears down and returns to disconnected")
    func disconnectResets() async {
        let machine = makeMachine(ec2: runningEC2())
        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)

        machine.disconnect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .disconnected)
        #expect(machine.instanceId == nil)
        #expect(machine.password == nil)
    }

    @Test("stop workstation stops the instance and disconnects")
    func stopWorkstationStopsInstance() async {
        let ec2 = runningEC2(id: "i-stop")
        let machine = makeMachine(ec2: ec2)
        machine.connect()
        await machine.awaitInFlightTask()
        #expect(machine.state == .connected)

        machine.stopWorkstation()
        await machine.awaitInFlightTask()

        #expect(machine.state == .disconnected)
        #expect(ec2.stopCount == 1)
        #expect(ec2.lastStoppedInstanceId == "i-stop")
    }

    // MARK: onLaunch

    @Test("onLaunch sweeps orphaned DCV files and does not auto-connect by default")
    func onLaunchSweepsWithoutAutoConnect() async {
        let dcv = MockDCVLauncher()
        let machine = makeMachine(ec2: runningEC2(), dcv: dcv)

        machine.onLaunch()
        await machine.awaitInFlightTask()

        #expect(dcv.sweepCount == 1)
        #expect(machine.state == .disconnected)
    }

    @Test("onLaunch auto-connects when configured")
    func onLaunchAutoConnects() async {
        let machine = makeMachine(
            ec2: runningEC2(),
            settings: AppSettings(autoConnect: true, autoReconnect: true, clipboardAutoClearSeconds: 30)
        )

        machine.onLaunch()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
    }

    // MARK: Notifications + logging (Phase H)

    @Test("a successful connect posts a Connected notification and logs transitions")
    func connectNotifiesAndLogs() async {
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: runningEC2(), notifier: notifier)

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(notifier.events.contains(.connected))
        #expect(machine.log.entries.contains { $0.message.contains("State:") })
    }

    @Test("stop workstation posts a Stopped notification")
    func stopNotifies() async {
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: runningEC2(), notifier: notifier)
        machine.connect()
        await machine.awaitInFlightTask()

        machine.stopWorkstation()
        await machine.awaitInFlightTask()

        #expect(notifier.events.contains(.stopped))
    }

    @Test("onLaunch requests notification authorization once")
    func onLaunchRequestsAuthorization() async {
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: runningEC2(), notifier: notifier)

        machine.onLaunch()
        await machine.awaitInFlightTask()
        // The auth request is fired on a detached Task; wait for it to run.
        await waitUntil { notifier.authorizationRequests >= 1 }

        #expect(notifier.authorizationRequests >= 1)
    }

    @Test("an expired-credentials recovery posts a sign-in-required notification")
    func reauthNotifiesSignIn() async {
        let ec2 = SequencedEC2Service(resolveResults: [
            .failure(StubExpiredError()),
            .success(.stub(id: "i-reauth", state: .running)),
        ])
        let notifier = MockNotifier()
        let machine = makeMachine(ec2: ec2, notifier: notifier, isExpired: { $0 is StubExpiredError })

        machine.connect()
        await machine.awaitInFlightTask()

        #expect(machine.state == .connected)
        #expect(notifier.events.contains(.signInRequired))
    }
}

@Suite("withStageTimeout")
struct StageTimeoutTests {
    @Test("returns the operation result when it finishes in time")
    func returnsResult() async throws {
        let value = try await withStageTimeout("fast", .seconds(10)) { 42 }
        #expect(value == 42)
    }

    @Test("throws StageTimeoutError when the operation is too slow")
    func throwsOnTimeout() async {
        await #expect(throws: StageTimeoutError.self) {
            try await withStageTimeout("slow", .milliseconds(10)) {
                try await Task.sleep(for: .seconds(5))
                return 0
            }
        }
    }
}
