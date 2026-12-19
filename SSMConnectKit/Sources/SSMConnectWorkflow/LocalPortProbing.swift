import Foundation

package enum PortProbeResult: Equatable, Sendable {
    case available
    case inUse(ownerProcess: String?)
}

package protocol LocalPortProbing: Sendable {
    func probe(port: Int) -> PortProbeResult
}

package struct AlwaysAvailableLocalPortProbe: LocalPortProbing {
    package init() {}
    package func probe(port: Int) -> PortProbeResult { .available }
}

package struct UnavailableLocalForward: Equatable, Sendable, Codable, Identifiable {
    package var id: String { "\(name):\(localPort)" }
    package let name: String
    package let localPort: Int
    package let reason: String
    package let ownerProcess: String?

    package init(name: String, localPort: Int, reason: String, ownerProcess: String?) {
        self.name = name
        self.localPort = localPort
        self.reason = reason
        self.ownerProcess = ownerProcess
    }

    package static func make(name: String, localPort: Int, ownerProcess: String?) -> UnavailableLocalForward {
        let reason: String
        if let ownerProcess, !ownerProcess.isEmpty {
            reason = "\(name): port \(localPort) is already in use by \(ownerProcess)"
        } else {
            reason = "\(name): port \(localPort) is already in use"
        }
        return UnavailableLocalForward(name: name, localPort: localPort, reason: reason, ownerProcess: ownerProcess)
    }
}
