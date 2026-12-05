#if os(Windows)
import Foundation
import SSMConnectDomain
import SSMConnectWorkflow

/// A browser installed on this Windows machine.
package struct WindowsBrowser: Equatable, Sendable {
    package let choice: ManagedBrowserChoice
    package let executable: URL
    package let version: String
}

/// Chrome and Zen discovery on Windows. Managed browsing supports installed Chrome in Separate
/// Browser mode, including Chrome after an automatic update.
package struct WindowsBrowserDiscovery: Sendable {
    package var environment: [String: String]

    package init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    private func roots(_ variables: String...) -> [URL] {
        variables.compactMap { environment[$0] }.map { URL(fileURLWithPath: $0) }
    }

    /// Installed Chrome and Zen, with their versions.
    package func installed() -> [WindowsBrowser] {
        var found: [WindowsBrowser] = []
        for root in roots("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA") {
            let application = root.appendingPathComponent("Google/Chrome/Application", isDirectory: true)
            let chrome = application.appendingPathComponent("chrome.exe")
            if FileManager.default.fileExists(atPath: chrome.path), let version = Self.chromeVersion(in: application) {
                found.append(WindowsBrowser(choice: .chrome, executable: chrome, version: version))
            }
        }
        for root in roots("ProgramFiles", "LOCALAPPDATA") {
            let directory = root.appendingPathComponent("Zen Browser", isDirectory: true)
            let zen = directory.appendingPathComponent("zen.exe")
            if FileManager.default.fileExists(atPath: zen.path), let version = Self.zenVersion(in: directory) {
                found.append(WindowsBrowser(choice: .zen, executable: zen, version: version))
            }
        }
        return found
    }

    package func installedSupported() -> [WindowsBrowser] {
        installed().filter { $0.choice == .chrome }
    }

    package func supported(_ choice: ManagedBrowserChoice, mode: BrowserMode) -> WindowsBrowser? {
        guard mode == .separate, choice == .automatic || choice == .chrome else { return nil }
        return installedSupported().first
    }

    /// Chrome keeps each version in a folder named after it beside chrome.exe; the highest one
    /// holding chrome.dll is the installed version.
    static func chromeVersion(in application: URL) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: application.path)) ?? []
        return names.filter { name in
            name.split(separator: ".").count == 4 && name.split(separator: ".").allSatisfy { Int($0) != nil }
                && FileManager.default.fileExists(atPath: application.appendingPathComponent(name).appendingPathComponent("chrome.dll").path)
        }.max { lhs, rhs in
            lhs.split(separator: ".").map { Int($0)! }.lexicographicallyPrecedes(rhs.split(separator: ".").map { Int($0)! })
        }
    }

    /// Zen records its version in application.ini beside zen.exe.
    static func zenVersion(in directory: URL) -> String? { BrowserVersions.zen(in: directory) }
}
#endif
