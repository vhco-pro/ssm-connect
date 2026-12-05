import WinSDK
import SSMConnectWorkflow

/// Asks Windows for a TCP loopback port outside its reserved ranges.
package enum WindowsLoopbackPort {
    package static func allocate() throws -> Int {
        var data = WSADATA()
        guard WSAStartup(0x0202, &data) == 0 else { throw allocationFailed() }
        defer { WSACleanup() }
        let handle = socket(AF_INET, Int32(SOCK_STREAM), Int32(IPPROTO_TCP.rawValue))
        guard handle != INVALID_SOCKET else { throw allocationFailed() }
        defer { closesocket(handle) }

        var address = sockaddr_in()
        address.sin_family = ADDRESS_FAMILY(AF_INET)
        address.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian
        var length = Int32(MemoryLayout<sockaddr_in>.size)
        let status = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { endpoint in
                guard bind(handle, endpoint, length) == 0 else { return SOCKET_ERROR }
                return getsockname(handle, endpoint, &length)
            }
        }
        guard status == 0, address.sin_port != 0 else { throw allocationFailed() }
        return Int(UInt16(bigEndian: address.sin_port))
    }

    private static func allocationFailed() -> TunnelError {
        .launchFailed(reason: "Windows could not allocate a local TCP port for workstation sign-in.")
    }
}
