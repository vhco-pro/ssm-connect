#if os(Windows)
import Foundation
import SSMConnectDomain
import SSMConnectWorkflow

/// A browser installed on this Windows machine.
package struct WindowsBrowser: Equatable, Sendable {
    /// The profile choice that selects it. Chromium-based browsers with no choice of their own are
    /// `.automatic`: only Automatic picks them.
    package let choice: ManagedBrowserChoice
    package let name: String
    package let executable: URL
    package let version: String
}

/// Browser discovery on Windows. Managed browsing supports any installed Chromium-based browser in
/// Separate Browser mode, including after an automatic update; they all accept the same profile
/// folder and PAC flags. Zen is found but deferred to #38.
package struct WindowsBrowserDiscovery: Sendable {
    package var environment: [String: String]

    package init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    /// A Chromium install: `<root>/<folder>/<executable>`, beside a version folder holding `library`.
    struct Chromium: Sendable {
        let choice: ManagedBrowserChoice
        let name: String
        let folder: String
        let executable: String
        let library: String
    }

    /// Chromium-based browsers in Automatic's order of preference.
    static let chromium: [Chromium] = [
        .init(choice: .chrome, name: "Google Chrome", folder: "Google/Chrome/Application", executable: "chrome.exe", library: "chrome.dll"),
        .init(choice: .chrome, name: "Google Chrome Beta", folder: "Google/Chrome Beta/Application", executable: "chrome.exe", library: "chrome.dll"),
        .init(choice: .chrome, name: "Google Chrome Dev", folder: "Google/Chrome Dev/Application", executable: "chrome.exe", library: "chrome.dll"),
        .init(choice: .chrome, name: "Google Chrome Canary", folder: "Google/Chrome SxS/Application", executable: "chrome.exe", library: "chrome.dll"),
        .init(choice: .chrome, name: "Chromium", folder: "Chromium/Application", executable: "chrome.exe", library: "chrome.dll"),
        .init(choice: .edge, name: "Microsoft Edge", folder: "Microsoft/Edge/Application", executable: "msedge.exe", library: "msedge.dll"),
        .init(choice: .edge, name: "Microsoft Edge Beta", folder: "Microsoft/Edge Beta/Application", executable: "msedge.exe", library: "msedge.dll"),
        .init(choice: .edge, name: "Microsoft Edge Dev", folder: "Microsoft/Edge Dev/Application", executable: "msedge.exe", library: "msedge.dll"),
        .init(choice: .edge, name: "Microsoft Edge Canary", folder: "Microsoft/Edge SxS/Application", executable: "msedge.exe", library: "msedge.dll"),
        .init(choice: .automatic, name: "Brave", folder: "BraveSoftware/Brave-Browser/Application", executable: "brave.exe", library: "chrome.dll"),
        .init(choice: .automatic, name: "Brave Beta", folder: "BraveSoftware/Brave-Browser-Beta/Application", executable: "brave.exe", library: "chrome.dll"),
        .init(choice: .automatic, name: "Brave Nightly", folder: "BraveSoftware/Brave-Browser-Nightly/Application", executable: "brave.exe", library: "chrome.dll"),
        .init(choice: .automatic, name: "Vivaldi", folder: "Vivaldi/Application", executable: "vivaldi.exe", library: "vivaldi.dll"),
    ]

    private func roots(_ variables: String...) -> [URL] {
        variables.compactMap { environment[$0] }.map { URL(fileURLWithPath: $0) }
    }

    /// Installed Chromium-based browsers and Zen, with their versions.
    package func installed() -> [WindowsBrowser] {
        var found: [WindowsBrowser] = []
        for browser in Self.chromium {
            for root in roots("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA") {
                let application = root.appendingPathComponent(browser.folder, isDirectory: true)
                let executable = application.appendingPathComponent(browser.executable)
                if FileManager.default.fileExists(atPath: executable.path),
                   let version = Self.chromiumVersion(in: application, library: browser.library) {
                    found.append(WindowsBrowser(choice: browser.choice, name: browser.name, executable: executable, version: version))
                }
            }
        }
        for root in roots("ProgramFiles", "LOCALAPPDATA") {
            let directory = root.appendingPathComponent("Zen Browser", isDirectory: true)
            let zen = directory.appendingPathComponent("zen.exe")
            if FileManager.default.fileExists(atPath: zen.path), let version = Self.zenVersion(in: directory) {
                found.append(WindowsBrowser(choice: .zen, name: "Zen", executable: zen, version: version))
            }
        }
        return found
    }

    package func installedSupported() -> [WindowsBrowser] {
        installed().filter { $0.choice != .zen }
    }

    /// Automatic takes the first installed Chromium-based browser; Chrome and Edge take any of
    /// their own channels. Only Separate Browser mode is supported.
    package func supported(_ choice: ManagedBrowserChoice, mode: BrowserMode) -> WindowsBrowser? {
        guard mode == .separate else { return nil }
        switch choice {
        case .automatic: return installedSupported().first
        case .chrome, .edge: return installedSupported().first { $0.choice == choice }
        case .firefox, .zen: return nil
        }
    }

    /// Chromium keeps each version in a folder named after it beside the executable; the highest
    /// one holding the browser's library is the installed version.
    static func chromiumVersion(in application: URL, library: String) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: application.path)) ?? []
        return names.filter { name in
            name.split(separator: ".").count == 4 && name.split(separator: ".").allSatisfy { Int($0) != nil }
                && FileManager.default.fileExists(atPath: application.appendingPathComponent(name).appendingPathComponent(library).path)
        }.max { lhs, rhs in
            lhs.split(separator: ".").map { Int($0)! }.lexicographicallyPrecedes(rhs.split(separator: ".").map { Int($0)! })
        }
    }

    /// Zen records its version in application.ini beside zen.exe.
    static func zenVersion(in directory: URL) -> String? { BrowserVersions.zen(in: directory) }
}
#endif