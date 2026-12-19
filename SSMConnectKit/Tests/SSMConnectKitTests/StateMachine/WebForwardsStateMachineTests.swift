import Foundation
import Testing
@testable import SSMConnectKit

private actor RecoveryWaitRecorder {
    private var values: [Duration] = []
    func record(_ delay: Duration) { values.append(delay) }
    func snapshot() -> [Duration] { values }
}

final class WebEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    func append(_ event: String) { lock.lock(); defer { lock.unlock() }; events.append(event) }
    var values: [String] { lock.lock(); defer { lock.unlock() }; return events }
}

struct FakeSSHKeyGenerator: SSHKeyGenerating {
    let recorder: WebEventRecorder
    func generate() async throws -> SSHKeyMaterial {
        recorder.append("key")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let publicKey = "ssh-ed25519 \(UUID().uuidString)"
        try BrowserPrivateFiles.write(Data("fixture-private-key".utf8), to: directory.appendingPathComponent("key"))
        try BrowserPrivateFiles.write(Data(publicKey.utf8), to: directory.appendingPathComponent("key.pub"))
        return SSHKeyMaterial(directory: directory, publicKey: publicKey)
    }
}

final class FakeInstanceConnect: InstanceConnectProviding, @unchecked Sendable {
    let recorder: WebEventRecorder
    var fail = false
    var error: Error?
    /// Holds each push this long, as a slow runner does, before the tunnel starts.
    var pushDelay: Duration?
    private(set) var publicKeys: [String] = []
    private(set) var user: String?
    init(_ recorder: WebEventRecorder) { self.recorder = recorder }
    func sendPublicKey(instanceId: String, user: String, publicKey: String,
                       region: String, credentials: AWSCredentials) async throws {
        if let pushDelay { try? await Task.sleep(for: pushDelay) }
        recorder.append("push")
        if let error { throw error }
        if fail { throw WebForwardsError.keyPushFailed }
        publicKeys.append(publicKey)
        self.user = user
    }
}

final class FakeSSHTunnel: SSHTunnelProviding, @unchecked Sendable {
    let recorder: WebEventRecorder
    var unavailable: [Capability] = []
    func unavailableCapabilities() -> [Capability] { unavailable }
    private(set) var handles: [MockTunnelHandle] = []
    private(set) var keyPaths: [String] = []
    private(set) var configurations: [WebForwardsConfiguration] = []
    var startErrors: [Error] = []
    var onStartError: (@Sendable () -> Void)?
    /// Starts entered, counted before the start delay, so a test can wait for one in progress.
    private(set) var startsBegun = 0
    /// Holds each start this long before returning its handle, so a test can act while starting.
    var startDelay: Duration?
    init(_ recorder: WebEventRecorder) { self.recorder = recorder }
    func start(session: SSMSessionResponse, region: String, instanceId: String, user: String,
               keyPath: String, configuration: WebForwardsConfiguration) async throws -> TunnelHandle {
        startsBegun += 1
        configurations.append(configuration)
        if let startDelay { try? await Task.sleep(for: startDelay) }
        if !startErrors.isEmpty {
            let error = startErrors.removeFirst()
            onStartError?()
            throw error
        }
        recorder.append("ssh")
        let handle = MockTunnelHandle()
        handles.append(handle)
        keyPaths.append(keyPath)
        return handle
    }
}

@MainActor final class FakeBrowserOpening: BrowserOpening {
    var launchCount = 0
    var fail = false
    var preflightError: Error?
    func preflight(profile: ConnectionProfile) throws { if let preflightError { throw preflightError } }
    func open(profile: ConnectionProfile) async throws {
        launchCount += 1
        if fail { throw BrowserBootstrapError.launchFailed }
    }
    func restore(profile: ConnectionProfile) throws {}
}

@Suite("Web forwards supervision")
@MainActor
struct WebForwardsStateMachineTests {
    @Test("WF-6 and WF-13: quitting runs both independent shutdown handlers")
    func multipleShutdownHandlers() {
        let shutdown = AppQuitHandler()
        var dcvStopped = false
        var webStopped = false
        shutdown.register { dcvStopped = true }
        shutdown.register { webStopped = true }
        shutdown.runShutdown()
        #expect(dcvStopped)
        #expect(webStopped)
    }

    func machine(recorder: WebEventRecorder, connector: FakeInstanceConnect, tunnel: FakeSSHTunnel,
                 ssm: MockSSMService, mappedUser: Bool = false) -> WebForwardsStateMachine {
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: mappedUser ? nil : "alice")
        ssm.onStartSSHSession = { recorder.append("session") }
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        return WebForwardsStateMachine(profile: profile, auth: MockAuthProvider(), ec2: ec2,
            ssm: ssm, instanceConnect: connector, keyGenerator: FakeSSHKeyGenerator(recorder: recorder),
            tunnel: tunnel, resolveUser: { _, _ in "mapped-user" },
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in })
    }

    func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
        try #require(condition())
    }

    @Test("AC-B1 and AC-B13: repeated Open waits for one SSH connection; browser failure keeps SSH")
    func browserOrchestration() async throws {
        let recorder = WebEventRecorder()
        let connector = FakeInstanceConnect(recorder)
        let tunnel = FakeSSHTunnel(recorder)
        let ssm = MockSSMService()
        let web = machine(recorder: recorder, connector: connector, tunnel: tunnel, ssm: ssm)
        let browser = FakeBrowserOpening()
        web.openBrowser(using: browser)
        web.openBrowser(using: browser)
        await web.awaitBrowserOpened()
        #expect(web.state == .on)
        #expect(ssm.startSSHSessionCount == 1)
        #expect(browser.launchCount == 1)
        #expect(ssm.startSessionCount == 0)
        browser.fail = true
        web.openBrowser(using: browser)
        await web.awaitBrowserOpened()
        #expect(web.browserErrorMessage != nil)
        #expect(web.isActive)
        #expect(web.state == .on)
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-B7: saved routing stays pending until Apply; staging does not stop SSH")
    func pendingRouting() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let web = machine(recorder: recorder, connector: FakeInstanceConnect(recorder), tunnel: tunnel, ssm: MockSSMService())
        web.connect()
        try await wait { web.state == .on }
        let applied = web.profile
        var saved = applied
        saved.webForwards?.socksPort = 1081
        web.apply(profile: saved, settings: .default)
        #expect(web.pendingProfile == saved)
        #expect(web.profile == applied)
        #expect(web.isActive)
        let browser = FakeBrowserOpening()
        web.openBrowser(using: browser)
        await web.awaitBrowserOpened()
        #expect(browser.launchCount == 0)
        #expect(web.isActive)
        await web.applyPendingConfiguration()
        try await wait { web.state == .on }
        #expect(web.profile == saved)
        #expect(tunnel.handles.count == 2)
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-3: generate key, SendSSHPublicKey, StartSession, spawn SSH in that order")
    func connectOrder() async throws {
        let recorder = WebEventRecorder()
        let connector = FakeInstanceConnect(recorder)
        let tunnel = FakeSSHTunnel(recorder)
        let ssm = MockSSMService()
        let machine = machine(recorder: recorder, connector: connector, tunnel: tunnel, ssm: ssm, mappedUser: true)
        machine.connect()
        try await wait { machine.state == .on || machine.state == .error }
        #expect(machine.state == .on)
        #expect(recorder.values == ["key", "push", "session", "ssh"])
        #expect(connector.user == "mapped-user")
        #expect(ssm.startSessionCount == 0)
        machine.stop()
        await machine.awaitStopped()
        #expect(tunnel.handles.first?.isActive == false)
        #expect(!FileManager.default.fileExists(atPath: URL(fileURLWithPath: tunnel.keyPaths[0]).deletingLastPathComponent().path))
    }

    @Test("AC-3: key authorization failure names SendSSHPublicKey and does not start a session")
    func permissionError() async throws {
        let recorder = WebEventRecorder()
        let connector = FakeInstanceConnect(recorder)
        connector.fail = true
        let tunnel = FakeSSHTunnel(recorder)
        let ssm = MockSSMService()
        let machine = machine(recorder: recorder, connector: connector, tunnel: tunnel, ssm: ssm)
        machine.connect()
        await machine.awaitStopped()
        #expect(machine.state == .error)
        #expect(machine.errorMessage?.contains("ec2-instance-connect:SendSSHPublicKey") == true)
        #expect(ssm.startSSHSessionCount == 0)
        #expect(tunnel.handles.isEmpty)
    }

    @Test("AC-4: web forwards do not launch DCV; disconnecting DCV leaves SSH active")
    func independentDCV() async throws {
        let recorder = WebEventRecorder()
        let connector = FakeInstanceConnect(recorder)
        let tunnel = FakeSSHTunnel(recorder)
        let ssm = MockSSMService()
        let web = machine(recorder: recorder, connector: connector, tunnel: tunnel, ssm: ssm)
        let viewer = MockDCVLauncher()
        let desktop = ConnectionStateMachine(authProvider: MockAuthProvider(), ec2: MockEC2Service(),
            ssm: MockSSMService(), tunnel: RecordingTunnelProvider(handles: [MockTunnelHandle()]),
            secrets: MockSecretsService(), dcv: viewer, readiness: StubReadinessProbe(),
            tunnelListener: StubTunnelListenerProbe(), instanceIds: MockInstanceIdStore(),
            clipboard: ClipboardManager(pasteboard: FakePasteboard(), autoClearAfter: nil),
            notifier: MockNotifier(), profile: .example)
        web.connect()
        try await wait { web.state == .on }
        #expect(viewer.launchCount == 0)
        #expect(desktop.state == .disconnected)
        desktop.connect()
        await desktop.awaitInFlightTask()
        #expect(desktop.state == .connected)
        #expect(viewer.launchCount == 1)
        desktop.disconnect()
        await desktop.awaitInFlightTask()
        #expect(desktop.state == .disconnected)
        #expect(web.isActive)
        #expect(web.state == .on)
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-5: unexpected SSH exit pushes a fresh key; user stop never reconnects")
    func reconnect() async throws {
        let recorder = WebEventRecorder()
        let connector = FakeInstanceConnect(recorder)
        let tunnel = FakeSSHTunnel(recorder)
        let ssm = MockSSMService()
        let machine = machine(recorder: recorder, connector: connector, tunnel: tunnel, ssm: ssm)
        machine.connect()
        try await wait { machine.state == .on }
        tunnel.handles[0].simulateDrop()
        try await wait { tunnel.handles.count == 2 && machine.state == .on }
        #expect(connector.publicKeys.count == 2)
        #expect(connector.publicKeys[0] != connector.publicKeys[1])
        machine.stop()
        await machine.awaitStopped()
        #expect(machine.state == .off)
        #expect(tunnel.handles.count == 2)
        #expect(tunnel.handles[1].terminateCount == 1)
    }

    private func recoveryMachine(ec2: LeaseEC2, tunnel: FakeSSHTunnel, connector: FakeInstanceConnect,
                                 ssm: MockSSMService = MockSSMService(), budget: Duration = .seconds(30 * 60),
                                 sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }) -> WebForwardsStateMachine {
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice")
        return WebForwardsStateMachine(profile: profile, auth: MockAuthProvider(), ec2: ec2,
            ssm: ssm, instanceConnect: connector, keyGenerator: FakeSSHKeyGenerator(recorder: connector.recorder),
            tunnel: tunnel, writePAC: { _, _ in URL(fileURLWithPath: "/tmp/synthetic-recovery.pac") },
            sleep: sleep, reconnectBackoff: .zero, recoveryBudget: budget)
    }

    @Test("REBUILD-04: Four expected absent-target misses do not exhaust the old three-attempt transport limit")
    func longReadinessWaitIsNotThreeBlindRetries() async throws {
        let recorder = WebEventRecorder()
        let ec2 = LeaseEC2()
        let tunnel = FakeSSHTunnel(recorder)
        let connector = FakeInstanceConnect(recorder)
        let waits = RecoveryWaitRecorder()
        let web = recoveryMachine(ec2: ec2, tunnel: tunnel, connector: connector, sleep: { await waits.record($0) })
        defer { web.stop() }
        web.connect()
        try await wait { web.state == .on }
        let originalProfile = web.profile
        ec2.onResolve = {
            if ec2.resolves <= 5 { throw EC2Error.noMatchingInstance(tagKey: "Name", tagValue: "synthetic") }
        }
        tunnel.handles[0].simulateDrop()
        try await wait { tunnel.handles.count == 2 && web.state == .on }
        #expect(ec2.resolves == 6 && ec2.starts == 0)
        #expect(await waits.snapshot() == [.zero, .seconds(15), .seconds(15), .seconds(15), .seconds(15)])
        #expect(web.profile == originalProfile)
        #expect(connector.publicKeys.count == 2 && connector.publicKeys[0] != connector.publicKeys[1])
        web.stop()
        await web.awaitStopped()
    }

    @Test("REBUILD-06: Native forwarding follows a replaced workstation with a fresh key, keeping its PAC")
    func forwardingFollowsAReplacement() async throws {
        let recorder = WebEventRecorder()
        let ec2 = LeaseEC2()
        let tunnel = FakeSSHTunnel(recorder)
        let connector = FakeInstanceConnect(recorder)
        let web = recoveryMachine(ec2: ec2, tunnel: tunnel, connector: connector)
        defer { web.stop() }
        web.connect()
        try await wait { web.state == .on }
        let originalPAC = web.pacURL
        ec2.instance = .stub(id: "i-11111111111111111", state: .running)
        tunnel.handles[0].simulateDrop()
        try await wait { tunnel.handles.count == 2 && web.state == .on }
        #expect(connector.publicKeys.count == 2 && tunnel.keyPaths[0] != tunnel.keyPaths[1])
        #expect(web.pacURL == originalPAC && web.errorMessage == nil)
        #expect(ec2.starts == 0)
        web.stop()
        await web.awaitStopped()
    }

    @Test("REBUILD-09: Native readiness recovery is bounded and never starts a stopped workstation",
          arguments: [false, true])
    func forwardingWaitBudgetAndCancellation(cancel: Bool) async throws {
        let recorder = WebEventRecorder()
        let ec2 = LeaseEC2()
        let tunnel = FakeSSHTunnel(recorder)
        let web = recoveryMachine(ec2: ec2, tunnel: tunnel, connector: FakeInstanceConnect(recorder),
                                  budget: .milliseconds(150), sleep: { try await Task.sleep(for: $0) })
        defer { web.stop() }
        web.connect()
        try await wait { web.state == .on }
        ec2.instance = .stub(state: .stopped)
        let started = ContinuousClock.now
        tunnel.handles[0].simulateDrop()
        try await wait { web.recoveryMessage != nil }
        if cancel { web.stop() }
        await web.awaitStopped()
        #expect(ContinuousClock.now - started < .seconds(2))
        #expect(web.state == (cancel ? .off : .error))
        if !cancel {
            #expect(web.errorMessage == StageTimeoutError(stage: "Native forwarding recovery").localizedDescription)
        }
        #expect(tunnel.handles.count == 1 && ec2.starts == 0)
    }

    @Test("REBUILD-06: Native ambiguous targets fail immediately instead of consuming a readiness budget")
    func forwardingAmbiguityIsTerminal() async throws {
        let recorder = WebEventRecorder()
        let ec2 = LeaseEC2()
        let tunnel = FakeSSHTunnel(recorder)
        let web = recoveryMachine(ec2: ec2, tunnel: tunnel, connector: FakeInstanceConnect(recorder))
        defer { web.stop() }
        web.connect()
        try await wait { web.state == .on }
        ec2.onResolve = { throw EC2Error.multipleMatchingInstances(tagKey: "Name", tagValue: "synthetic", count: 2) }
        tunnel.handles[0].simulateDrop()
        await web.awaitStopped()
        #expect(web.state == .error && ec2.resolves == 2)
        #expect(web.recoveryMessage == nil && tunnel.handles.count == 1)
    }

    @Test("Explicit Turn On preserves cold-start behavior; automatic recovery is the no-start path")
    func explicitTurnOnCanStillStartTheSelectedWorkstation() async throws {
        let recorder = WebEventRecorder()
        let ec2 = MockEC2Service()
        let tunnel = FakeSSHTunnel(recorder)
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice")
        let web = WebForwardsStateMachine(profile: profile, auth: MockAuthProvider(), ec2: ec2,
            ssm: MockSSMService(), instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/synthetic-recovery.pac") })
        defer { web.stop() }
        for expectedStarts in 1...2 {
            web.connect()
            try await wait { web.state == .on }
            #expect(ec2.startCount == expectedStarts)
            web.stop()
            await web.awaitStopped()
        }
    }

    @Test("REBUILD-06: SDK permission denial terminates forwarding recovery without transport retries",
          arguments: ["ec2", "ssm", "eic"])
    func forwardingSDKDenialDoesNotRetry(stage: String) async throws {
        let recorder = WebEventRecorder()
        let ec2 = LeaseEC2()
        let ssm = MockSSMService()
        let tunnel = FakeSSHTunnel(recorder)
        let connector = FakeInstanceConnect(recorder)
        let web = recoveryMachine(ec2: ec2, tunnel: tunnel, connector: connector, ssm: ssm)
        defer { web.stop() }
        web.connect()
        try await wait { web.state == .on }
        let denied = unmodeledAWSServiceError(typeName: stage == "ec2" ? "UnauthorizedOperation" : "AccessDeniedException",
                                            message: "synthetic permission denial", statusCode: .forbidden)
        if stage == "ec2" { ec2.onResolve = { throw denied } }
        if stage == "ssm" { ssm.waitError = denied }
        if stage == "eic" { connector.error = denied }
        tunnel.handles[0].simulateDrop()
        await web.awaitStopped()
        #expect(web.state == .error && web.errorMessage != nil)
        #expect(ec2.resolves == 2)
        #expect(tunnel.handles.count == 1 && connector.publicKeys.count == 1)
    }

    @Test("REBUILD-09: Ordinary forwarding cold starts retain their configured SSM readiness window")
    func explicitForwardingColdStartWaitsPastRecoverySlice() async throws {
        let recorder = WebEventRecorder()
        let ec2 = MockEC2Service()
        let ssm = MockSSMService()
        let tunnel = FakeSSHTunnel(recorder)
        ssm.onWaitForSSMOnline = { timeout in
            #expect(timeout == ConnectionTimeouts.default.ssm)
            try await Task.sleep(for: .seconds(35))
        }
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice")
        let web = WebForwardsStateMachine(profile: profile, auth: MockAuthProvider(), ec2: ec2,
            ssm: ssm, instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/synthetic-recovery.pac") })
        defer { web.stop() }
        let started = ContinuousClock.now
        web.connect()
        let deadline = started.advanced(by: .seconds(50))
        while web.state == .starting, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(web.state == .on && web.errorMessage == nil)
        #expect(ContinuousClock.now - started >= .seconds(35))
        #expect(ec2.startCount == 1)
        web.stop()
        await web.awaitStopped()
    }

    // MARK: macOS teardown paths (T81, AC-18)

    func recordingMachine(_ termination: RecordingTermination, quit: AppQuitHandler, tunnel: FakeSSHTunnel,
                          recorder: WebEventRecorder,
                          instanceConnect: FakeInstanceConnect? = nil) -> WebForwardsStateMachine {
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice")
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        return WebForwardsStateMachine(platform: termination.platform, profile: profile, log: ConnectionLog(),
            auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: instanceConnect ?? FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }, quit: quit)
    }

    @Test("Quitting the app ends the web forwards' ssh process")
    func quitEndsSSH() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let termination = RecordingTermination()
        let quit = AppQuitHandler()
        let web = recordingMachine(termination, quit: quit, tunnel: tunnel, recorder: recorder)
        web.connect()
        try await wait { web.state == .on }
        let pid = try #require(tunnel.handles.first?.processIdentifier)
        quit.runShutdown()
        #expect(termination.pids == [pid])
    }

    @Test("Turning web forwards off while they start ends the ssh that start opens")
    func stopWhileStartingEndsSSH() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        tunnel.startDelay = .milliseconds(300)
        // The steps before the ssh start take longer than any fixed wait on a slow runner, so wait
        // for the start itself instead.
        let connector = FakeInstanceConnect(recorder)
        connector.pushDelay = .milliseconds(200)
        let web = recordingMachine(RecordingTermination(), quit: AppQuitHandler(), tunnel: tunnel, recorder: recorder,
                                   instanceConnect: connector)
        web.connect()
        #expect(web.state == .starting)
        try await wait { tunnel.startsBegun == 1 }
        web.stop()
        await web.awaitStopped()
        #expect(web.state == .off)
        let handle = try #require(tunnel.handles.first)
        #expect(handle.terminateCount == 1)
        #expect(!handle.isActive)
    }

    // MARK: Port isolation (#60)

    final class FakeLocalPortProbe: LocalPortProbing, @unchecked Sendable {
        private let lock = NSLock()
        private var busyPorts: [Int: String?] = [:]
        init(_ busy: [Int: String?] = [:]) { self.busyPorts = busy }
        func setBusy(_ port: Int, owner: String?) { lock.withLock { busyPorts[port] = owner } }
        func setFree(_ port: Int) { _ = lock.withLock { busyPorts.removeValue(forKey: port) } }
        func probe(port: Int) -> PortProbeResult {
            lock.withLock {
                if let owner = busyPorts[port] { return .inUse(ownerProcess: owner) }
                return .available
            }
        }
    }

    @Test("AC-01: busy local forward is isolated while SOCKS and free forwards start")
    func busyLocalForwardIsolated() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe([4466: "Code.exe"])
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1080,
            localForwards: [
                .init(name: "Dashboard (Local)", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/"),
                .init(name: "Metrics", localPort: 9090, remoteHost: "127.0.0.1", remotePort: 9090, openPath: "/"),
            ]
        )
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .on }
        let config = try #require(tunnel.configurations.first)
        #expect(config.socksPort == 1080)
        #expect(config.localForwards.map(\.localPort) == [9090])
        #expect(web.unavailableForwards.count == 1)
        #expect(web.unavailableForwards.first?.name == "Dashboard (Local)")
        #expect(web.unavailableForwards.first?.localPort == 4466)
        #expect(web.unavailableForwards.first?.ownerProcess == "Code.exe")
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-02: busy SOCKS port fails before auth or AWS calls and does not retry")
    func busySocksPortFailsBeforeAWS() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe([1080: "ssh"])
        let auth = MockAuthProvider()
        let ec2 = MockEC2Service()
        let ssm = MockSSMService()
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)
        let web = WebForwardsStateMachine(
            profile: profile, auth: auth, ec2: ec2, ssm: ssm,
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .error }
        #expect(web.errorMessage?.contains("1080") == true)
        #expect(ec2.resolveCount == 0)
        #expect(ec2.startCount == 0)
        #expect(ssm.startSSHSessionCount == 0)
        #expect(tunnel.startsBegun == 0)
    }

    @Test("AC-03: local-only profile with all forwards busy fails before AWS calls")
    func allLocalForwardsBusyFailsBeforeAWS() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe([4466: nil])
        let auth = MockAuthProvider()
        let ssm = MockSSMService()
        let ec2 = MockEC2Service()
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: nil,
            localForwards: [.init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/")]
        )
        let web = WebForwardsStateMachine(
            profile: profile, auth: auth, ec2: ec2, ssm: ssm,
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .error }
        #expect(web.errorMessage?.contains("4466") == true)
        #expect(ec2.resolveCount == 0)
        #expect(ssm.startSSHSessionCount == 0)
    }

    @Test("AC-04: TOCTOU port race re-probes once and succeeds with remaining forwards")
    func toctouRaceIsolatesAndRetries() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe()
        tunnel.startErrors = [WebForwardsError.sshNotReady]
        tunnel.onStartError = { probe.setBusy(4466, owner: "node") }
        let ssm = MockSSMService()
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1080,
            localForwards: [
                .init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/"),
                .init(name: "Metrics", localPort: 9090, remoteHost: "127.0.0.1", remotePort: 9090, openPath: "/"),
            ]
        )
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: ssm,
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .on }
        #expect(tunnel.startsBegun == 2)
        #expect(ssm.startSSHSessionCount == 2)
        #expect(tunnel.configurations.last?.localForwards.map(\.localPort) == [9090])
        #expect(web.unavailableForwards.map(\.localPort) == [4466])
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-06: freed forward is restored on reconnect and removed from unavailableForwards")
    func freedForwardRestoredOnReconnect() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe([4466: "Code.exe"])
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1080,
            localForwards: [.init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/")]
        )
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .on }
        #expect(web.unavailableForwards.map(\.localPort) == [4466])

        probe.setFree(4466)
        tunnel.handles[0].simulateDrop()
        try await wait { tunnel.startsBegun == 2 && web.state == .on }
        #expect(tunnel.configurations.last?.localForwards.map(\.localPort) == [4466])
        #expect(web.unavailableForwards.isEmpty)
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-01: real loopback TCP listener is detected by MacOSLocalPortProbe and omitted from SSHArguments")
    func realLoopbackPortIsolatedFromSSHArguments() async throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        try #require(fd >= 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        try #require(bound)
        try #require(listen(fd, 8) == 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        let busyPort = Int(UInt16(bigEndian: addr.sin_port))
        let probe = MacOSLocalPortProbe()
        if case .available = probe.probe(port: busyPort) {
            Issue.record("Expected MacOSLocalPortProbe to detect real listener on port \(busyPort)")
        }

        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1088,
            localForwards: [
                .init(name: "Busy", localPort: busyPort, remoteHost: "127.0.0.1", remotePort: 8080, openPath: "/"),
                .init(name: "Free", localPort: 19091, remoteHost: "127.0.0.1", remotePort: 9091, openPath: "/"),
            ]
        )
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .on }
        let filtered = try #require(tunnel.configurations.first)
        let args = try SSHArguments.webForwards(
            pluginPath: "/usr/local/bin/session-manager-plugin", region: "eu-west-1",
            instanceId: "i-12345", user: "alice", keyPath: "/tmp/key", configuration: filtered, style: .posix
        )
        #expect(args.contains("127.0.0.1:1088"))
        #expect(args.contains("127.0.0.1:19091:127.0.0.1:9091"))
        #expect(!args.contains("127.0.0.1:\(busyPort):127.0.0.1:8080"))
        #expect(web.unavailableForwards.map(\.localPort) == [busyPort])
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-02: busy SOCKS port during auto-reconnect is terminal with zero retries and zero auth calls")
    func busySocksPortTerminalOnAutoReconnect() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe()
        let sleeps = RecoveryWaitRecorder()
        let auth = MockAuthProvider()
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: auth, ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") },
            sleep: { await sleeps.record($0) }
        )
        web.connect()
        try await wait { web.state == .on }
        let authCountAfterInitial = auth.authenticateCallCount + auth.refreshCallCount
        probe.setBusy(1080, owner: "ssh")
        tunnel.handles[0].simulateDrop()
        try await wait { web.state == .error }
        #expect(web.errorMessage?.contains("1080") == true)
        #expect(auth.authenticateCallCount + auth.refreshCallCount == authCountAfterInitial)
        // Exactly 1 sleep before the reconnect attempt, then 0 further retries because portInUse is terminal.
        #expect(await sleeps.snapshot().count == 1)
    }

    @Test("AC-04: TunnelError.localPortInUse TOCTOU reuses session and busy SOCKS on recheck fails with portInUse")
    func toctouLocalPortInUseAndBusySocksRecheck() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = FakeLocalPortProbe()
        tunnel.startErrors = [TunnelError.localPortInUse(port: 4466, pid: nil, processName: "node")]
        tunnel.onStartError = { probe.setBusy(4466, owner: "node") }
        let ssm = MockSSMService()
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1080,
            localForwards: [.init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/")]
        )
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: ssm,
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            portProbe: probe,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web.connect()
        try await wait { web.state == .on }
        #expect(tunnel.startsBegun == 2)
        #expect(ssm.startSSHSessionCount == 1)
        #expect(web.unavailableForwards.map(\.localPort) == [4466])
        web.stop()
        await web.awaitStopped()

        // Now verify re-probe finding SOCKS busy fails with portInUse.
        let tunnel2 = FakeSSHTunnel(recorder)
        let probe2 = FakeLocalPortProbe()
        tunnel2.startErrors = [WebForwardsError.sshNotReady]
        tunnel2.onStartError = { probe2.setBusy(1080, owner: "proxy") }
        let web2 = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel2,
            portProbe: probe2,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web2.connect()
        try await wait { web2.state == .error }
        #expect(web2.errorMessage?.contains("1080") == true)
        #expect(tunnel2.startsBegun == 1)
    }

    // MARK: Auto-recovery & launch restore (#59)

    @Test("AC-01 & AC-02: connect/stop persist desiredOn; explicit launch restores running workstation and never starts stopped workstation")
    func launchRestoreRespectsDesiredStateAndNeverStartsStoppedWorkstation() async throws {
        let store = InMemoryKeyValueStore()
        let recorder = WebEventRecorder()
        let tunnel1 = FakeSSHTunnel(recorder)
        let ec2Running = MockEC2Service()
        ec2Running.resolveResult = .success(.stub(state: .running))
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)

        let web1 = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2Running, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel1,
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web1.connect()
        try await wait { web1.state == .on }
        // Simulate quit without user stop: desiredOn stays true.
        web1.terminateForQuit()

        // Fresh instance on explicit launch restores automatically when workstation is running.
        let tunnel2 = FakeSSHTunnel(recorder)
        let web2 = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2Running, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel2,
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web2.onLaunch(explicit: true)
        try await wait { web2.state == .on }
        #expect(tunnel2.startsBegun == 1)

        // Fresh instance on explicit launch never starts a stopped workstation (Q1: A).
        let ec2Stopped = MockEC2Service()
        ec2Stopped.resolveResult = .success(.stub(state: .stopped))
        let webStopped = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2Stopped, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: FakeSSHTunnel(recorder),
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") },
            sleep: { _ in }, recoveryBudget: .milliseconds(50)
        )
        webStopped.onLaunch(explicit: true)
        try await wait { webStopped.state == .error }
        #expect(ec2Stopped.startCount == 0)

        // AC-02: explicit stop clears desiredOn so next launch stays off.
        web2.stop()
        await web2.awaitStopped()
        let ec2AfterStop = MockEC2Service()
        let web3 = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2AfterStop, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: FakeSSHTunnel(recorder),
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        web3.onLaunch(explicit: true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(web3.state == .off)
        #expect(ec2AfterStop.resolveCount == 0)
    }

    @Test("AC-03 & AC-04: transient failure on attempt 1 and 6 consecutive drops retry with capped exponential backoff and reset after on")
    func exponentialBackoffRetriesAttemptOneAndResetsAfterSuccess() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        // 6 transient failures in a row (attempt 1 + 5 retries), then success, then drop + 1 failure + success.
        tunnel.startErrors = Array(repeating: WebForwardsError.sshNotReady, count: 6)
        let sleeps = RecoveryWaitRecorder()
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)

        let web = WebForwardsStateMachine(
            profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") },
            sleep: { await sleeps.record($0) },
            reconnectBackoff: .seconds(5), maxReconnectBackoff: .seconds(120)
        )
        web.connect()
        try await wait { web.state == .on }
        let initialSleeps = await sleeps.snapshot()
        #expect(initialSleeps == [.seconds(5), .seconds(10), .seconds(20), .seconds(40), .seconds(80), .seconds(120)])

        // Drop after success: backoff resets to base 5s.
        tunnel.startErrors = [WebForwardsError.sshNotReady]
        tunnel.handles[0].simulateDrop()
        try await wait { tunnel.handles.count == 2 && web.state == .on }
        let allSleeps = await sleeps.snapshot()
        #expect(allSleeps.suffix(2) == [.seconds(5), .seconds(10)])
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-05: terminal errors stop immediately with zero retry sleeps")
    func terminalErrorsDoNotRetry() async throws {
        let terminalErrors: [Error] = [
            WebForwardsError.invalidConfiguration("bad config"),
            WebForwardsError.keyPushFailed,
            WebForwardsError.portInUse("port 1080 busy"),
            AuthError.roleAccessDenied(accountId: "123456789012", roleName: "Admin", detail: nil),
            CapabilityError.missing(.sessionManagerPlugin),
            EC2Error.instanceTerminated(instanceId: "i-123"),
        ]
        for terminalError in terminalErrors {
            let recorder = WebEventRecorder()
            let tunnel = FakeSSHTunnel(recorder)
            tunnel.startErrors = [terminalError]
            let sleeps = RecoveryWaitRecorder()
            let ec2 = MockEC2Service()
            ec2.resolveResult = .success(.stub(state: .running))
            var profile = ConnectionProfile.example
            profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)
            let web = WebForwardsStateMachine(
                profile: profile, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
                instanceConnect: FakeInstanceConnect(recorder),
                keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
                writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") },
                sleep: { await sleeps.record($0) }
            )
            web.connect()
            try await wait { web.state == .error }
            #expect(await sleeps.snapshot().isEmpty)
        }
    }

    @Test("AC-06: expired sign-in enters waitingForSignIn immediately and resumes when AuthorizationSession becomes ready")
    func signInExpiryWaitsAndResumesOnReady() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        var profile = ConnectionProfile.example
        profile.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)

        final class SignInGatedAuthProvider: AuthProviding, @unchecked Sendable {
            private let lock = NSLock()
            private var _refreshResult: Result<AWSCredentials, Error> = .failure(AuthError.signInRequired)
            private var _signInResult: Result<AWSCredentials, Error> = .success(.stub)
            var refreshResult: Result<AWSCredentials, Error> {
                get { lock.withLock { _refreshResult } }
                set { lock.withLock { _refreshResult = newValue } }
            }
            var signInResult: Result<AWSCredentials, Error> {
                get { lock.withLock { _signInResult } }
                set { lock.withLock { _signInResult = newValue } }
            }
            func authenticate(profile: ConnectionProfile) async throws -> AWSCredentials { try signInResult.get() }
            func refreshIfNeeded(profile: ConnectionProfile) async throws -> AWSCredentials { try refreshResult.get() }
            func signIn(profile: ConnectionProfile) async throws -> AWSCredentials { try signInResult.get() }
        }

        let authProvider = SignInGatedAuthProvider()
        let session = AuthorizationSession(profile: profile, provider: authProvider)

        let store = InMemoryKeyValueStore()
        WebForwardsDesiredStateStore(store: store).setDesired(true, for: profile.id)

        let web = WebForwardsStateMachine(
            profile: profile, auth: session, ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") }, sleep: { _ in }
        )
        let started = ContinuousClock.now
        web.onLaunch(explicit: true)
        try await wait { web.waitingForSignIn }
        // Must detect sign-in required immediately, not wait 300s authenticate timeout.
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(web.state == .starting)
        #expect(web.recoveryMessage?.isEmpty == false)

        // Completing interactive sign-in transitions AuthorizationSession to .ready and resumes web forwards.
        authProvider.refreshResult = .success(.stub)
        authProvider.signInResult = .success(.stub)
        session.signIn()
        try await wait { web.state == .on }
        #expect(!web.waitingForSignIn)
        web.stop()
        await web.awaitStopped()
    }

    @Test("AC-07: openBrowser settles during backoff and profile switch preserves old desiredOn while clearing unavailableForwards")
    func openBrowserSettlesAndProfileSwitchPreservesDesiredState() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        tunnel.startErrors = [WebForwardsError.sshNotReady]
        let gate = AsyncStream<Void>.makeStream()
        let store = InMemoryKeyValueStore()
        let ec2 = MockEC2Service()
        ec2.resolveResult = .success(.stub(state: .running))
        var profileA = ConnectionProfile.example
        profileA.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1080)
        var profileB = ConnectionProfile.example
        profileB.id = UUID()
        profileB.name = "Second"
        profileB.webForwards = .init(enabled: true, sshUser: "alice", socksPort: 1081)

        let web = WebForwardsStateMachine(
            profile: profileA, auth: MockAuthProvider(), ec2: ec2, ssm: MockSSMService(),
            instanceConnect: FakeInstanceConnect(recorder),
            keyGenerator: FakeSSHKeyGenerator(recorder: recorder), tunnel: tunnel,
            desiredStateStore: store,
            writePAC: { _, _ in URL(fileURLWithPath: "/tmp/test.pac") },
            sleep: { _ in for await _ in gate.stream { break } }
        )
        let browser = FakeBrowserOpening()
        web.openBrowser(using: browser)
        await web.awaitBrowserOpened()
        #expect(!web.isOpeningBrowser)
        #expect(web.browserErrorMessage != nil)
        #expect(web.isRetryingOrWaiting)
        #expect(web.recoveryMessage?.isEmpty == false)

        // Switching to profileB cancels profileA's backoff without clearing profileA's desiredOn.
        web.apply(profile: profileB, settings: .default)
        gate.continuation.finish()
        try await Task.sleep(for: .milliseconds(50))
        #expect(web.profile.id == profileB.id)
        #expect(WebForwardsDesiredStateStore(store: store).isDesired(for: profileA.id))
        #expect(web.unavailableForwards.isEmpty)
        web.stop()
        await web.awaitStopped()
    }
}
