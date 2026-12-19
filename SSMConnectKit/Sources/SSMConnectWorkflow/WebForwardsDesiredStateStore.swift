import Foundation
import SSMConnectDomain

@MainActor
package final class WebForwardsDesiredStateStore {
    private static let key = "ssmconnect.webForwardsDesired.v1"
    private let store: any KeyValueStoring

    package init(store: any KeyValueStoring) {
        self.store = store
    }

    package func isDesired(for id: UUID) -> Bool {
        read()[id.uuidString.lowercased()] == true
    }

    package func setDesired(_ desired: Bool, for id: UUID) {
        var map = read()
        if desired {
            map[id.uuidString.lowercased()] = true
        } else {
            map.removeValue(forKey: id.uuidString.lowercased())
        }
        if let data = try? JSONEncoder().encode(map) {
            try? store.setValues([Self.key: data])
        }
    }

    private func read() -> [String: Bool] {
        guard let data = store.data(forKey: Self.key),
              let map = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            return [:]
        }
        return map
    }
}
