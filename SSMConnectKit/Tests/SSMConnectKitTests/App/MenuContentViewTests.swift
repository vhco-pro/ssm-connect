import Foundation
import Testing
@testable import SSMConnectKit
import SSMConnectUI

@Suite("MenuContentView local forward rows")
@MainActor
struct MenuContentViewTests {
    struct StaticPortProbe: LocalPortProbing {
        let busy: [Int: String?]
        func probe(port: Int) -> PortProbeResult {
            if let owner = busy[port] { return .inUse(ownerProcess: owner) }
            return .available
        }
    }

    @Test("AC-05: unavailable local forwards are disabled with their reason even when openPath is empty")
    func unavailableLocalForwardsDisabledWithReason() async throws {
        let recorder = WebEventRecorder()
        let tunnel = FakeSSHTunnel(recorder)
        let probe = StaticPortProbe(busy: [4466: "Code.exe", 5000: nil])
        var profile = ConnectionProfile.example
        profile.webForwards = .init(
            enabled: true, sshUser: "alice", socksPort: 1080,
            localForwards: [
                .init(name: "Dashboard", localPort: 4466, remoteHost: "127.0.0.1", remotePort: 4466, openPath: "/"),
                .init(name: "Raw", localPort: 5000, remoteHost: "127.0.0.1", remotePort: 5000, openPath: nil),
                .init(name: "Metrics", localPort: 9090, remoteHost: "127.0.0.1", remotePort: 9090, openPath: "/metrics"),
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
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while web.state != .on, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(web.state == .on)

        let rows = MenuContentView.localForwardRows(for: web)
        #expect(rows.count == 3)

        let dashboard = try #require(rows.first { $0.forward.name == "Dashboard" })
        #expect(!dashboard.isOpenEnabled)
        #expect(dashboard.unavailableReason == "Dashboard: port 4466 is already in use by Code.exe")

        let raw = try #require(rows.first { $0.forward.name == "Raw" })
        #expect(!raw.isOpenEnabled)
        #expect(raw.forward.openPath == nil)
        #expect(raw.unavailableReason == "Raw: port 5000 is already in use")

        let metrics = try #require(rows.first { $0.forward.name == "Metrics" })
        #expect(metrics.isOpenEnabled)
        #expect(metrics.unavailableReason == nil)

        web.stop()
        await web.awaitStopped()
    }
}
