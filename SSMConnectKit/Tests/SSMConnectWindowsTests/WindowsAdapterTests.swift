#if os(Windows)
import Foundation
import Testing
import WinSDK
@testable import SSMConnectDomain
@testable import SSMConnectWindows
@testable import SSMConnectWorkflow

/// Core-side Windows adapters (T17, AC-19, AC-16, AC-17).
@Suite("Windows adapters")
struct WindowsAdapterTests {
    static func temporary() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ssm-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    static var system32: String { (ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows") + "\\System32" }

    // MARK: Private files

    @Test("A private file is written with an owner-only DACL and replaced atomically")
    func privateFiles() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("leases/lease.json")
        try WindowsPrivateFiles.write(Data("one".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("one".utf8))
        #expect(WindowsPrivateFiles.isOwnerOnly(file))
        #expect(WindowsPrivateFiles.isOwnerOnly(file.deletingLastPathComponent()))
        try WindowsPrivateFiles.write(Data("two".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("two".utf8))
        #expect(WindowsPrivateFiles.isOwnerOnly(file))
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["lease.json"])
    }

    @Test("A file anyone else may read is not owner-only")
    func widenedFile() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("lease.json")
        try WindowsPrivateFiles.write(Data("x".utf8), to: file)
        #expect(try Self.run(Self.system32 + "\\icacls.exe", [file.nativePath, "/grant", "*S-1-1-0:R"]) == 0)
        #expect(!WindowsPrivateFiles.isOwnerOnly(file))
        #expect(!OwnerOnlyFiles.windows.isOwnerOnly(file, [:]))
    }

    @Test("A junction is never written through")
    func reparsePoint() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let junction = root.appendingPathComponent("junction")
        #expect(try Self.run(Self.system32 + "\\cmd.exe", ["/c", "mklink", "/J", junction.nativePath, target.nativePath]) == 0)
        #expect(throws: WindowsPrivateFiles.Failure.reparsePoint) { try WindowsPrivateFiles.write(Data("x".utf8), to: junction) }
        #expect(throws: WindowsPrivateFiles.Failure.reparsePoint) { try WindowsPrivateFiles.directory(junction) }
    }

    @Test("The publication lock excludes a second holder")
    func lock() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let lockFile = root.appendingPathComponent(".editor-publication.lock")
        var ran = false
        try OwnerOnlyFiles.windows.withExclusiveLock(lockFile) {
            ran = true
            #expect(throws: RemoteSSHError.configurationConflict) { try OwnerOnlyFiles.windows.withExclusiveLock(lockFile) {} }
        }
        #expect(ran && WindowsPrivateFiles.isOwnerOnly(lockFile))
        try OwnerOnlyFiles.windows.withExclusiveLock(lockFile) {}
    }

    // MARK: Key-value store

    @Test("The key-value store persists data and strings in an owner-only file")
    func keyValueStore() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("SSM Connect/settings.json")
        let store = WindowsKeyValueStore.make(url: url)
        store.set(Data([1, 2, 3]), forKey: "ssmconnect.profiles.v1")
        store.set("22222222-2222-4222-8222-222222222222", forKey: "ssmconnect.activeProfileID.v1")
        let reopened = WindowsKeyValueStore.make(url: url)
        #expect(reopened.data(forKey: "ssmconnect.profiles.v1") == Data([1, 2, 3]))
        #expect(reopened.string(forKey: "ssmconnect.activeProfileID.v1") == "22222222-2222-4222-8222-222222222222")
        reopened.set(nil, forKey: "ssmconnect.profiles.v1")
        #expect(WindowsKeyValueStore.make(url: url).data(forKey: "ssmconnect.profiles.v1") == nil)
        #expect(WindowsPrivateFiles.isOwnerOnly(url))
    }

    // MARK: Tools and process launch

    @Test("The agent gets an available loopback port when its remote port is unavailable locally")
    func agentLoopbackPort() throws {
        var data = WSADATA()
        try #require(WSAStartup(0x0202, &data) == 0)
        defer { WSACleanup() }
        let held = socket(AF_INET, Int32(SOCK_STREAM), Int32(IPPROTO_TCP.rawValue))
        try #require(held != INVALID_SOCKET)
        defer { closesocket(held) }

        var address = sockaddr_in()
        address.sin_family = ADDRESS_FAMILY(AF_INET)
        address.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian
        var length = Int32(MemoryLayout<sockaddr_in>.size)
        let status = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { endpoint in
                guard bind(held, endpoint, length) == 0 else { return SOCKET_ERROR }
                return getsockname(held, endpoint, &length)
            }
        }
        try #require(status == 0)
        let heldPort = Int(UInt16(bigEndian: address.sin_port))
        let selected = try WindowsLoopbackPort.allocate()
        #expect(selected != heldPort)

        let listener = socket(AF_INET, Int32(SOCK_STREAM), Int32(IPPROTO_TCP.rawValue))
        try #require(listener != INVALID_SOCKET)
        defer { closesocket(listener) }
        address.sin_port = UInt16(selected).bigEndian
        let bindStatus = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, length) }
        }
        #expect(bindStatus == 0)
    }

    @Test("Tools are found where they are installed, and missing ones are reported")
    func tools() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("app", isDirectory: true)
        let system = root.appendingPathComponent("Windows", isDirectory: true)
        let local = root.appendingPathComponent("Local", isDirectory: true)
        let environment = ["SystemRoot": system.path, "LOCALAPPDATA": local.path, "ProgramFiles": root.appendingPathComponent("PF").path]
        let empty = WindowsTools(helperDirectory: helper, environment: environment)
        let missing = empty.missing([.sessionManagerPlugin, .openSSH, .visualStudioCode])
        #expect(missing == [.sessionManagerPlugin, .openSSH, .visualStudioCode], "\(missing) \(String(describing: empty.pluginPath)) \(String(describing: empty.sshPath)) \(String(describing: empty.vsCodePath))")
        for file in [helper.appendingPathComponent("session-manager-plugin.exe"),
                     system.appendingPathComponent("System32/OpenSSH/ssh.exe"),
                     local.appendingPathComponent("Programs/Microsoft VS Code/Code.exe")] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: Self.system32 + "\\where.exe", toPath: file.path)
        }
        let tools = WindowsTools(helperDirectory: helper, environment: environment)
        #expect(tools.missing([.sessionManagerPlugin, .openSSH, .visualStudioCode]).isEmpty)
        #expect(tools.pluginPath == helper.appendingPathComponent("session-manager-plugin.exe").nativePath)
        #expect(tools.vsCodePath?.hasSuffix("Code.exe") == true)
    }

    @Test("DCV Viewer is found where its MSI installs it, under Program Files (x86), or under Program Files")
    func dcvViewer() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let x64 = root.appendingPathComponent("PF"), x86 = root.appendingPathComponent("PF86")
        let environment = ["ProgramFiles": x64.path, "ProgramFiles(x86)": x86.path]
        #expect(WindowsTools(helperDirectory: root, environment: environment).dcvViewerPath == nil)
        let viewer = x86.appendingPathComponent("NICE/DCV/Client/bin/dcvviewer.exe")
        try FileManager.default.createDirectory(at: viewer.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: Self.system32 + "\\where.exe", toPath: viewer.path)
        #expect(WindowsTools(helperDirectory: root, environment: environment).dcvViewerPath == viewer.nativePath)
        let native = x64.appendingPathComponent("NICE/DCV/Client/bin/dcvviewer.exe")
        try FileManager.default.createDirectory(at: native.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: Self.system32 + "\\where.exe", toPath: native.path)
        #expect(WindowsTools(helperDirectory: root, environment: environment).dcvViewerPath == native.nativePath)
    }

    @Test("A child process is started with the shared plugin command line")
    func launch() throws {
        let process = try WindowsProcessLauncher.start(Self.system32 + "\\cmd.exe", arguments: ["/c", "exit", "3"])
        process.waitUntilExit()
        #expect(process.terminationStatus == 3)
        let session = SSMSessionResponse(sessionId: "s", streamUrl: "wss://x", tokenValue: "synthetic-token-for-argv-test")
        let launch = try PluginArguments.portForward(session: session, region: "eu-central-1", instanceId: "i-1",
                                                     localPort: 18443, remotePort: 8443)
        let arguments = launch.arguments
        #expect(arguments.count == 5 && arguments[1] == "eu-central-1" && arguments[2] == "StartSession" && arguments[3].isEmpty)
        #expect(arguments[0] == "AWS_SSM_START_SESSION_RESPONSE")
        #expect(!arguments.contains { $0.contains(session.tokenValue) || $0.contains(session.streamUrl) })
        let response = try #require(launch.environment[arguments[0]])
        let fields = try JSONDecoder().decode([String: String].self, from: Data(response.utf8))
        #expect(fields == ["SessionId": session.sessionId, "StreamUrl": session.streamUrl, "TokenValue": session.tokenValue])
        #expect(arguments[4].contains("AWS-StartPortForwardingSession") && arguments[4].contains("18443"))
    }

    // MARK: Browsers

    @Test("Automatic and explicit Separate Browser still select Chrome after a Chrome update")
    func browsers() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let programFiles = root.appendingPathComponent("PF", isDirectory: true)
        let chrome = programFiles.appendingPathComponent("Google/Chrome/Application", isDirectory: true)
        try FileManager.default.createDirectory(at: chrome.appendingPathComponent("158.0.8127.108"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: chrome.appendingPathComponent("158.0.8127.37"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: chrome.appendingPathComponent("chrome.exe").path, contents: Data())
        FileManager.default.createFile(atPath: chrome.appendingPathComponent("158.0.8127.108/chrome.dll").path, contents: Data())
        FileManager.default.createFile(atPath: chrome.appendingPathComponent("158.0.8127.37/chrome.dll").path, contents: Data())
        let zen = programFiles.appendingPathComponent("Zen Browser", isDirectory: true)
        try FileManager.default.createDirectory(at: zen, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: zen.appendingPathComponent("zen.exe").path, contents: Data())
        try Data("[App]\r\nName=Zen\r\nVersion=1.23.1b\r\n".utf8).write(to: zen.appendingPathComponent("application.ini"))
        let discovery = WindowsBrowserDiscovery(environment: ["ProgramFiles": programFiles.path])
        #expect(Set(discovery.installed().map { "\($0.choice.rawValue) \($0.version)" }) == ["chrome 158.0.8127.108", "zen 1.23.1b"])
        #expect(discovery.installedSupported().map(\.choice) == [.chrome])
        #expect(discovery.supported(.chrome, mode: .separate)?.version == "158.0.8127.108")
        #expect(discovery.supported(.automatic, mode: .separate)?.choice == .chrome)
        #expect(discovery.supported(.automatic, mode: .existing) == nil)
        #expect(discovery.supported(.chrome, mode: .existing) == nil)
        #expect(discovery.supported(.zen, mode: .existing) == nil)
        #expect(discovery.supported(.zen, mode: .separate) == nil)
        #expect(discovery.supported(.edge, mode: .separate) == nil)
        #expect(WindowsBrowserDiscovery(environment: [:]).installedSupported().isEmpty)
    }

    @Test("Separate Browser accepts Chrome Canary, Edge and other Chromium-based browsers without Chrome stable")
    func chromiumBrowsers() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let local = root.appendingPathComponent("Local", isDirectory: true)
        let programFiles = root.appendingPathComponent("PF86", isDirectory: true)
        func install(_ base: URL, _ folder: String, _ executable: String, _ library: String, _ version: String) throws -> URL {
            let application = base.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: application.appendingPathComponent(version), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: application.appendingPathComponent(executable).path, contents: Data())
            FileManager.default.createFile(atPath: application.appendingPathComponent(version).appendingPathComponent(library).path, contents: Data())
            return application.appendingPathComponent(executable)
        }
        let canary = try install(local, "Google/Chrome SxS/Application", "chrome.exe", "chrome.dll", "161.0.8208.0")
        let edge = try install(programFiles, "Microsoft/Edge/Application", "msedge.exe", "msedge.dll", "143.0.3650.75")
        let brave = try install(local, "BraveSoftware/Brave-Browser/Application", "brave.exe", "chrome.dll", "143.1.85.118")
        // A Chromium folder with no versioned library is a leftover, not an install.
        let leftover = local.appendingPathComponent("Vivaldi/Application", isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: leftover.appendingPathComponent("vivaldi.exe").path, contents: Data())

        let discovery = WindowsBrowserDiscovery(environment: ["ProgramFiles(x86)": programFiles.path, "LOCALAPPDATA": local.path])
        #expect(discovery.installedSupported().map(\.name) == ["Google Chrome Canary", "Microsoft Edge", "Brave"])
        #expect(discovery.supported(.automatic, mode: .separate)?.executable == canary)
        #expect(discovery.supported(.chrome, mode: .separate)?.version == "161.0.8208.0")
        #expect(discovery.supported(.edge, mode: .separate)?.executable == edge)
        #expect(discovery.supported(.edge, mode: .existing) == nil)
        #expect(discovery.supported(.firefox, mode: .separate) == nil)

        let braveOnly = WindowsBrowserDiscovery(environment: ["LOCALAPPDATA": local.path])
        try FileManager.default.removeItem(at: canary.deletingLastPathComponent())
        #expect(braveOnly.supported(.automatic, mode: .separate)?.executable == brave)
        #expect(braveOnly.supported(.chrome, mode: .separate) == nil)
    }
}
#endif
