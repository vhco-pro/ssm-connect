import Foundation
import Testing
@testable import SSMConnectDomain
@testable import SSMConnectHelperCore
@testable import SSMConnectHelperProtocol
@testable import SSMConnectWorkflow

/// The helper commands behind the Windows and Linux shells' macOS parity (T54, AC-29): every command
/// the parity inventory names exists, and each keeps the rule the macOS interface applies.
@Suite("macOS parity commands")
@MainActor
struct ParityCommandTests {
    typealias Fixture = HelperCommandTests.Fixture

    /// `contracts/macos-parity.json`, found from this file's place in the repository.
    static func inventoryCommands() throws -> Set<String> {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("contracts/macos-parity.json"))
        let document = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(document["entries"] as? [[String: Any]])
        var names: Set<String> = []
        for entry in entries {
            guard let helper = entry["helper"] as? [String: Any] else { continue }
            if let command = helper["command"] as? String { names.insert(command) }
            if let commands = helper["commands"] as? [String] { names.formUnion(commands) }
            if let cancel = helper["cancel"] as? [String: Any], let otherwise = cancel["otherwise"] as? String { names.insert(otherwise) }
        }
        return names
    }

    static func outcome(_ f: Fixture, _ id: String) -> String {
        switch f.outbox.result(id) {
        case .completed: return "completed"
        case let .failed(error): return "failed:\(error.code)"
        case .cancelled: return "cancelled"
        case nil: return f.outbox.rejection(id).map { "rejected:\($0.code)" } ?? "none"
        }
    }

    static func second() -> ConnectionProfile {
        var profile = HelperCommandTests.configured()
        profile.id = UUID(uuidString: "66666666-6666-4666-8666-666666666666")!
        profile.name = "Second"
        return profile
    }

    @Test("Every command the parity inventory names is in the helper's command table")
    func inventoryNamesOnlyKnownCommands() async throws {
        let f = try await HelperCommandTests.fixture()
        let table = f.runtime.commands()
        let names = try Self.inventoryCommands()
        #expect(names.count > 20)
        for name in names.sorted() { #expect(table[name] != nil, "no helper command \(name)") }
    }

    @Test("Deleting the active profile makes the first remaining one active, and the last profile cannot be deleted")
    func deleteRules() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, Self.second())
        try await HelperCommandTests.save(f, HelperCommandTests.configured())
        await HelperCommandTests.run(f, "d1", "deleteProfile", ["id": HelperCommandTests.configured().id.uuidString])
        #expect(Self.outcome(f, "d1") == "completed")
        #expect(f.runtime.profiles.activeProfile.id == Self.second().id)
        await HelperCommandTests.run(f, "d2", "deleteProfile", ["id": Self.second().id.uuidString])
        #expect(Self.outcome(f, "d2") == "failed:lastProfile")
        #expect(f.runtime.profiles.profiles.map(\.id) == [Self.second().id])
    }

    @Test("Deleting an attached profile leaves its file untouched")
    func deleteKeepsAttachedFile() async throws {
        let f = try await HelperCommandTests.fixture(profileFiles: PortableProfileFiles(replace: AttachedFileWriter.replace))
        try await HelperCommandTests.save(f, Self.second())
        let file = f.root.appendingPathComponent("workstation.json")
        try ProfileDocumentCodec.write(try PortableProfileDocument(profile: HelperCommandTests.configured()), format: .json).write(to: file)
        let bytes = try Data(contentsOf: file)
        await HelperCommandTests.run(f, "i", "importProfile", ["path": file.path, "attach": "true"])
        guard case let .completed(imported) = f.outbox.result("i"), let id = imported["id"] else { Issue.record("import failed"); return }
        await HelperCommandTests.run(f, "d", "deleteProfile", ["id": id])
        #expect(Self.outcome(f, "d") == "completed")
        #expect(try Data(contentsOf: file) == bytes)
        #expect(f.runtime.profiles.attachments[try #require(UUID(uuidString: id))] == nil)
    }

    @Test("Duplicating a profile adds a copy with a new identity, as on macOS")
    func duplicate() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, HelperCommandTests.configured())
        await HelperCommandTests.run(f, "c", "duplicateProfile", ["id": HelperCommandTests.configured().id.uuidString])
        guard case let .completed(value) = f.outbox.result("c") else { Issue.record("duplicate: \(Self.outcome(f, "c"))"); return }
        let copy = try #require(f.runtime.profiles.profiles.first { $0.id.uuidString == value["id"] })
        #expect(copy.id != HelperCommandTests.configured().id && copy.name == "Workstation Copy")
    }

    @Test("Open VS Code follows a replaced workstation without review and leaves the desktop connected")
    func openEditorFollowsAReplacement() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, HelperCommandTests.configured(webForwards: true, editor: true))
        await HelperCommandTests.run(f, "c", "connect")
        await HelperCommandTests.run(f, "setup", "installEditorSetup", ["consent": "true"])
        await HelperCommandTests.run(f, "e1", "openEditor")
        #expect(Self.outcome(f, "e1") == "completed")
        f.ec2.resolveResult = .success(EC2Instance(id: "i-0fedcba9876543210", state: .running, privateIpAddress: "10.0.0.2"))
        await HelperCommandTests.run(f, "e2", "openEditor")
        #expect(Self.outcome(f, "e2") == "completed")
        let lease = f.root.appendingPathComponent("access")
            .appendingPathComponent(HelperCommandTests.configured().id.uuidString).appendingPathComponent("lease.json")
        let rebound = try JSONDecoder().decode(RemoteSSHLease.self, from: Data(contentsOf: lease))
        #expect(rebound.instanceID == "i-0fedcba9876543210")
        #expect(f.runtime.editor.isActive && f.runtime.details()["editor.state"] == "active")
        #expect(f.runtime.connection.state == .connected)
    }

    @Test("With no command running, cancelEditorRecovery ends editor recovery started by the workflow")
    func cancelRunningRecovery() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, HelperCommandTests.configured(editor: true))
        await HelperCommandTests.run(f, "setup", "installEditorSetup", ["consent": "true"])
        await HelperCommandTests.run(f, "e", "openEditor")
        #expect(Self.outcome(f, "e") == "completed")
        f.ec2.resolveDelay = .seconds(5)
        f.runtime.editor.reconnectExistingWorkspace()
        #expect(f.runtime.editor.isRecovering)
        await HelperCommandTests.run(f, "x", "cancelEditorRecovery")
        #expect(Self.outcome(f, "x") == "completed")
        #expect(!f.runtime.editor.isRecovering)
    }

    @Test("Until Zen arrives on Windows and Linux, Apply Browser Setup and Restore Browser Settings refuse naming the browser and change nothing")
    func zenActionsRefuse() async throws {
        let f = try await HelperCommandTests.fixture()
        var profile = HelperCommandTests.configured(webForwards: true)
        profile.webForwards?.browserMode = .existing
        try await HelperCommandTests.save(f, profile)
        let before = try FileManager.default.subpathsOfDirectory(atPath: f.root.path).sorted()
        for (id, command) in [("a", "applyBrowserSetup"), ("r", "restoreBrowserSettings")] {
            await HelperCommandTests.run(f, id, command)
            guard case let .failed(error) = f.outbox.result(id) else { Issue.record("\(command): \(Self.outcome(f, id))"); continue }
            #expect(error.code == "browserUnavailable", "\(command) failed with \(error.code)")
            #expect(error.message.contains("Zen"), "\(command): \(error.message)")
        }
        #expect(try FileManager.default.subpathsOfDirectory(atPath: f.root.path).sorted() == before)
        #expect(f.outbox.launches("browser").isEmpty)
    }

    // MARK: Waking from sleep (T70, AC-18)

    static func connects(_ f: Fixture) -> Int {
        f.runtime.log.entries.filter { $0.message.hasPrefix("Connecting to") }.count
    }

    static func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("systemWake ends and reconnects a connected desktop whose tunnel no longer answers, as macOS does on wake")
    func wakeReconnectsADeadTunnel() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, HelperCommandTests.configured())
        let original = MockTunnelHandle()
        f.tunnel.startResult = .success(original)
        await HelperCommandTests.run(f, "c", "connect")
        #expect(f.runtime.connection.state == .connected)
        f.tunnel.startResult = .success(MockTunnelHandle())
        f.readiness.answering = false
        await HelperCommandTests.run(f, "w", "systemWake")
        #expect(Self.outcome(f, "w") == "completed")
        f.readiness.answering = true
        await Self.waitUntil { Self.connects(f) == 2 && f.runtime.connection.state == .connected }
        #expect(Self.connects(f) == 2, "the desktop was not reconnected")
        #expect(original.terminateCount == 1, "the dead tunnel's plugin was left running")
        #expect(f.runtime.connection.state == .connected)
        #expect(f.runtime.log.entries.contains { $0.message.contains("after wake from sleep") })
    }

    @Test("systemWake leaves a connected desktop whose tunnel still answers alone")
    func wakeLeavesAHealthyTunnel() async throws {
        let f = try await HelperCommandTests.fixture()
        try await HelperCommandTests.save(f, HelperCommandTests.configured())
        await HelperCommandTests.run(f, "c", "connect")
        await HelperCommandTests.run(f, "w", "systemWake")
        #expect(Self.outcome(f, "w") == "completed")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(Self.connects(f) == 1)
        #expect(f.runtime.connection.state == .connected)
    }

    // MARK: App launch (remote-vscode §16, restore-on-explicit-launch)

    /// Opens the editor once, so its intent is remembered, then ends its access as Quit does.
    static func quitWithRememberedEditor(_ f: Fixture) async throws {
        try await HelperCommandTests.save(f, HelperCommandTests.configured(editor: true))
        await HelperCommandTests.run(f, "setup", "installEditorSetup", ["consent": "true"])
        await HelperCommandTests.run(f, "e", "openEditor")
        #expect(Self.outcome(f, "e") == "completed")
        f.runtime.editor.terminateForQuit()
        #expect(!f.runtime.editor.isActive)
    }

    @Test("appLaunch from an explicit launch restores the remembered workspace's access without opening VS Code")
    func explicitLaunchRestoresEditorAccess() async throws {
        let f = try await HelperCommandTests.fixture()
        try await Self.quitWithRememberedEditor(f)
        let lease = f.root.appendingPathComponent("access")
            .appendingPathComponent(HelperCommandTests.configured().id.uuidString).appendingPathComponent("lease.json")
        #expect(!FileManager.default.fileExists(atPath: lease.path))
        await HelperCommandTests.run(f, "l", "appLaunch", ["explicit": "true"])
        #expect(Self.outcome(f, "l") == "completed")
        await f.runtime.editor.awaitOpening()
        #expect(f.runtime.editor.isActive, "editor access was not restored: \(f.runtime.editor.errorMessage ?? "no error")")
        #expect(FileManager.default.fileExists(atPath: lease.path))
        #expect(f.outbox.launches("vsCode").count == 1, "a launch opened another VS Code window")
    }

    @Test("appLaunch returns while the restore runs, so Cancel Recovery is not refused as busy")
    func explicitLaunchLeavesTheEditorWorkflowFree() async throws {
        let f = try await HelperCommandTests.fixture()
        try await Self.quitWithRememberedEditor(f)
        f.ec2.resolveDelay = .seconds(5)
        await HelperCommandTests.run(f, "l", "appLaunch", ["explicit": "true"])
        #expect(Self.outcome(f, "l") == "completed")
        #expect(f.runtime.editor.isRecovering)
        await HelperCommandTests.run(f, "x", "cancelEditorRecovery")
        #expect(Self.outcome(f, "x") == "completed")
        #expect(!f.runtime.editor.isRecovering)
    }

    @Test("appLaunch from a sign-in launch leaves remembered editor access stopped")
    func loginLaunchDoesNotRestoreEditorAccess() async throws {
        let f = try await HelperCommandTests.fixture()
        try await Self.quitWithRememberedEditor(f)
        await HelperCommandTests.run(f, "l", "appLaunch", ["explicit": "false"])
        #expect(Self.outcome(f, "l") == "completed")
        #expect(!f.runtime.editor.isRecovering && !f.runtime.editor.isOpening)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!f.runtime.editor.isActive)
    }

    // MARK: Web forwards and the editor after a sleep (T76, AC-18)

    static func waitUntil(seconds: Int, _ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    static func saveSettings(_ f: Fixture, autoReconnect: Bool) async {
        await HelperCommandTests.run(f, "settings-\(UUID())", "saveSettings", ["autoReconnect": String(autoReconnect)])
    }

    @Test("When a sleep ends the web forwards' SSH process, Reconnect automatically brings them back with a fresh key")
    func webForwardsReconnectAfterSSHExit() async throws {
        let f = try await HelperCommandTests.fixture()
        await Self.saveSettings(f, autoReconnect: true)
        try await HelperCommandTests.save(f, HelperCommandTests.configured(webForwards: true))
        await HelperCommandTests.run(f, "w", "startWebForwards")
        #expect(Self.outcome(f, "w") == "completed")
        let first = try #require(f.ssh.started.first)
        first.handle.simulateDrop(code: 255, stderr: "Connection closed by remote host")
        await Self.waitUntil(seconds: 15) { f.ssh.started.count == 2 && f.runtime.web.state == .on }
        #expect(f.ssh.started.count == 2)
        #expect(f.runtime.web.state == .on && f.runtime.web.errorMessage == nil)
        let second = try #require(f.ssh.started.last)
        #expect(second.keyPath != first.keyPath)
        #expect(!FileManager.default.fileExists(atPath: first.keyPath))
        await HelperCommandTests.run(f, "x", "stopWebForwards")
    }

    @Test("When a sleep ends the web forwards' SSH process with Reconnect automatically off, they stop with an error")
    func webForwardsStopAfterSSHExitWithoutReconnect() async throws {
        let f = try await HelperCommandTests.fixture()
        await Self.saveSettings(f, autoReconnect: false)
        try await HelperCommandTests.save(f, HelperCommandTests.configured(webForwards: true))
        await HelperCommandTests.run(f, "w", "startWebForwards")
        #expect(Self.outcome(f, "w") == "completed")
        let first = try #require(f.ssh.started.first)
        first.handle.simulateDrop(code: 255, stderr: "Connection closed by remote host")
        await Self.waitUntil(seconds: 5) { f.runtime.web.state == .error }
        #expect(f.runtime.web.state == .error)
        #expect(f.runtime.web.errorMessage?.isEmpty == false)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(f.ssh.started.count == 1)
    }

    @Test("A recovery request for an editor lease that expired during a sleep starts recovery and ends with the editor active")
    func expiredEditorLeaseRecovers() async throws {
        let f = try await HelperCommandTests.fixture()
        let profile = HelperCommandTests.configured(editor: true)
        try await HelperCommandTests.save(f, profile)
        await HelperCommandTests.run(f, "setup", "installEditorSetup", ["consent": "true"])
        await HelperCommandTests.run(f, "e", "openEditor")
        #expect(Self.outcome(f, "e") == "completed")
        #expect(f.runtime.editor.isActive)
        let leaseURL = f.root.appendingPathComponent("access/\(profile.id.uuidString)/lease.json")
        let lease = try JSONDecoder().decode(RemoteSSHLease.self, from: Data(contentsOf: leaseURL))
        // Slow enough for the recovery to be seen while it runs.
        f.ec2.resolveDelay = .milliseconds(500)
        try EditorRecoveryRequest(lease: lease, reason: .expired).write(for: leaseURL)
        await Self.waitUntil(seconds: 5) { f.runtime.editor.isRecovering }
        #expect(f.runtime.editor.isRecovering)
        await Self.waitUntil(seconds: 10) { !f.runtime.editor.isRecovering }
        #expect(!f.runtime.editor.isRecovering)
        #expect(f.runtime.editor.isActive)
        #expect(f.runtime.editor.errorMessage == nil)
    }

    struct BusyPortProbe: LocalPortProbing {
        let busyPort: Int
        let owner: String?
        func probe(port: Int) -> PortProbeResult {
            port == busyPort ? .inUse(ownerProcess: owner) : .available
        }
    }

    @Test("AC-05: details() exposes web.unavailableForwards alongside web.state On and openForward refuses it")
    func unavailableForwardInDetailsAndRefusedByOpenForward() async throws {
        let f = try await HelperCommandTests.fixture(portProbe: BusyPortProbe(busyPort: 4466, owner: "Code.exe"))
        var profile = HelperCommandTests.configured(webForwards: true)
        profile.webForwards?.localForwards = [
            .init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/"),
            .init(name: "Metrics", localPort: 9090, remoteHost: "127.0.0.1", remotePort: 9090, openPath: "/metrics"),
        ]
        try await HelperCommandTests.save(f, profile)
        await HelperCommandTests.run(f, "w", "startWebForwards")
        #expect(Self.outcome(f, "w") == "completed")
        let details = f.runtime.details()
        #expect(details["web.state"] == "On")
        let raw = try #require(details["web.unavailableForwards"])
        let items = try JSONDecoder().decode([UnavailableLocalForward].self, from: Data(raw.utf8))
        #expect(items.count == 1)
        #expect(items.first?.name == "Dashboard")
        #expect(items.first?.localPort == 4466)
        #expect(items.first?.ownerProcess == "Code.exe")

        await HelperCommandTests.run(f, "open-busy", "openForward", ["name": "Dashboard"])
        guard case let .failed(error) = f.outbox.result("open-busy") else {
            Issue.record("Expected openForward to fail for unavailable forward")
            return
        }
        #expect(error.code == "portInUse")
        #expect(error.message.contains("4466"))

        await HelperCommandTests.run(f, "open-free", "openForward", ["name": "Metrics"])
        #expect(Self.outcome(f, "open-free") == "completed")
        await HelperCommandTests.run(f, "x", "stopWebForwards")
    }

    // MARK: Web forwards auto-recovery (AC-01, AC-07)

    struct TransientFailingSSH: SSHTunnelProviding {
        func unavailableCapabilities() -> [Capability] { [] }
        func start(session: SSMSessionResponse, region: String, instanceId: String, user: String, keyPath: String,
                   configuration: WebForwardsConfiguration) async throws -> TunnelHandle {
            throw WebForwardsError.sshNotReady
        }
    }

    @Test("AC-01: appLaunch(explicit: true) restores web forwards when desiredOn is true and stays off after stop")
    func appLaunchRestoresWebForwardsWhenDesiredOn() async throws {
        let keyValues = InMemoryKeyValueStore()
        let f1 = try await HelperCommandTests.fixture(keyValues: keyValues)
        try await HelperCommandTests.save(f1, HelperCommandTests.configured(webForwards: true))
        await HelperCommandTests.run(f1, "w", "startWebForwards")
        #expect(Self.outcome(f1, "w") == "completed")
        #expect(f1.runtime.web.state == .on)
        f1.runtime.web.terminateForQuit()

        let f2 = try await HelperCommandTests.fixture(keyValues: keyValues)
        await HelperCommandTests.run(f2, "l", "appLaunch", ["explicit": "true"])
        #expect(Self.outcome(f2, "l") == "completed")
        await Self.waitUntil(seconds: 5) { f2.runtime.web.state == .on }
        #expect(f2.runtime.web.state == .on)
        #expect(f2.runtime.details()["web.waitingForSignIn"] == "false")

        await HelperCommandTests.run(f2, "stop", "stopWebForwards")
        #expect(Self.outcome(f2, "stop") == "completed")
        f2.runtime.web.terminateForQuit()

        let f3 = try await HelperCommandTests.fixture(keyValues: keyValues)
        await HelperCommandTests.run(f3, "l2", "appLaunch", ["explicit": "true"])
        #expect(Self.outcome(f3, "l2") == "completed")
        try? await Task.sleep(for: .milliseconds(150))
        #expect(f3.runtime.web.state == .off)
        #expect(f3.ssh.started.isEmpty)
    }

    @Test("AC-07: stopWebForwards succeeds without busy rejection while startWebForwards is retrying in backoff")
    func stopWebForwardsSucceedsDuringBackoff() async throws {
        let f = try await HelperCommandTests.fixture(sshProvider: TransientFailingSSH())
        await Self.saveSettings(f, autoReconnect: true)
        try await HelperCommandTests.save(f, HelperCommandTests.configured(webForwards: true))

        await HelperCommandTests.run(f, "start", "startWebForwards")
        #expect(Self.outcome(f, "start") == "completed")
        #expect(f.runtime.web.state == .starting)
        #expect(f.runtime.web.isRetryingOrWaiting)
        let details = f.runtime.details()
        #expect(details["web.waitingForSignIn"] == "false")
        #expect(details["web.recoveryMessage"]?.isEmpty == false)

        await HelperCommandTests.run(f, "stop", "stopWebForwards")
        #expect(f.outbox.rejection("stop") == nil)
        #expect(Self.outcome(f, "stop") == "completed")
        #expect(f.runtime.web.state == .off)
    }
}
