import Foundation

/// The key-value store behind profiles, settings and editor recovery on Windows and Linux: one
/// JSON document, rewritten in full through the platform's private-file writer on every change.
/// Values are data or strings, as `KeyValueStoring` uses them.
package final class FileKeyValueStore: KeyValueStoring {
    private enum Value: Codable { case data(Data), string(String) }
    package let url: URL
    private let write: (Data, URL) throws -> Void
    private var values: [String: Value]?
    private var revision: Data?
    private static let processLock = NSLock()
    #if os(Windows)
    private static let lockFiles = OwnerOnlyFiles.windows
    #else
    private static let lockFiles = OwnerOnlyFiles.posix
    #endif

    package init(url: URL, write: @escaping (Data, URL) throws -> Void) {
        self.url = url
        self.write = write
        do {
            let document = try Self.readDocument(url)
            values = try document.map { try JSONDecoder().decode([String: Value].self, from: $0) } ?? [:]
            revision = document
        } catch {
            // An existing unreadable store must not be overwritten as if this were a new install.
            values = nil
        }
    }

    package func data(forKey key: String) -> Data? {
        if case let .data(value) = values?[key] { return value }
        return nil
    }

    package func string(forKey key: String) -> String? {
        if case let .string(value) = values?[key] { return value }
        return nil
    }

    package func set(_ value: Any?, forKey key: String) {
        try? setValues([key: value])
    }

    package func requireReadable() throws {
        guard values != nil else { throw LocalStateError.unreadable }
    }

    package func setValues(_ changes: [String: Any?]) throws {
        guard var next = values else { throw LocalStateError.unreadable }
        for (key, value) in changes {
            switch value {
            case let data as Data: next[key] = .data(data)
            case let string as String: next[key] = .string(string)
            default: next[key] = nil
            }
        }
        let lockURL = url.appendingPathExtension("lock")
        do {
            try Self.processLock.withLock {
                try BrowserPrivateFiles.directory(url.deletingLastPathComponent())
                try Self.lockFiles.withExclusiveLock(lockURL) {
                    guard try Self.readDocument(url) == revision else { throw LocalStateError.changedSinceRead }
                    let document = try JSONEncoder().encode(next)
                    try write(document, url)
                    values = next
                    revision = document
                }
            }
        } catch let failure as LocalStateError {
            throw failure
        } catch {
            throw LocalStateError.writeFailed
        }
    }

    private static func readDocument(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile { return nil }
    }
}

package enum LocalStateError: LocalizedError, Equatable {
    case unreadable, writeFailed, changedSinceRead, attachmentWriteFailed

    package var errorDescription: String? {
        switch self {
        case .unreadable:
            "SSM Connect could not read its saved settings. Repair or restore the settings file, then restart SSM Connect."
        case .writeFailed:
            "SSM Connect could not save its settings. Check the settings folder's permissions and available space, then try again."
        case .changedSinceRead:
            "The saved settings changed in another session. Restart SSM Connect to load the latest settings before trying again."
        case .attachmentWriteFailed:
            "The profile file was saved, but SSM Connect could not save its local settings. Repair the settings folder, then reload the attached profile."
        }
    }
}

/// Versions of installed browsers that every platform reads the same way.
package enum BrowserVersions {
    /// Zen records its version as `Version=` in application.ini beside its executable.
    package static func zen(in directory: URL) -> String? {
        guard let text = try? String(contentsOf: directory.appendingPathComponent("application.ini"), encoding: .utf8) else { return nil }
        return text.split(whereSeparator: \.isNewline).lazy
            .first { $0.hasPrefix("Version=") }
            .map { String($0.dropFirst("Version=".count)).trimmingCharacters(in: .whitespaces) }
    }
}
