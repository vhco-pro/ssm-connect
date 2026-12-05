import Foundation
import Testing
@testable import SSMConnectDomain
@testable import SSMConnectHelperCore
@testable import SSMConnectWorkflow
#if os(Windows)
import WinSDK
#elseif os(Linux)
import CLinuxXattrs
import Glibc
#endif

/// Saving an attached profile file replaces only that file, as on macOS: the folder the user keeps
/// it in (Documents, a team share) keeps its own access rules, and the file keeps its mode (T28,
/// AC-14).
@Suite("Attached profile file writer")
@MainActor
struct AttachedFileWriterTests {
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("attached-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Saving leaves the file's folder as it was")
    func folderUntouched() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #if os(Windows)
        // A temporary folder inherits the profile's rules, which also admit SYSTEM and Administrators.
        #expect(!OwnerOnlyFiles.windows.isOwnerOnly(folder, [:]))
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        #endif
        let file = folder.appendingPathComponent("workstation.json")
        let files = PortableProfileFiles(replace: AttachedFileWriter.replace)
        let document = try PortableProfileDocument(profile: HelperCommandTests.configured())
        let first = try files.save(document, to: file, expected: nil, beforeCommit: {})
        _ = try files.save(document, to: file, expected: first, beforeCommit: {
            let staged = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix(".ssm-profile-") }
            let stage = try #require(staged.first)
            #expect(staged.count == 1)
            #if os(Windows)
            #expect(WindowsPrivateFiles.isOwnerOnly(stage))
            #else
            #expect((try FileManager.default.attributesOfItem(atPath: stage.path)[.posixPermissions] as? Int) == 0o600)
            #endif
        })
        #if os(Windows)
        #expect(!OwnerOnlyFiles.windows.isOwnerOnly(folder, [:]))
        #expect(WindowsPrivateFiles.isOwnerOnly(file))
        #else
        #expect((try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int) == 0o755)
        #endif
        #expect(try files.read(file).document.id == document.id)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["workstation.json"])
    }

    @Test("Saving refuses read-only files and hard links")
    func unsafeTargetsAreRefused() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("workstation.json")
        let linked = folder.appendingPathComponent("linked.json")
        let original = Data("existing".utf8)
        try original.write(to: file)
        #if os(Windows)
        try #require(file.nativePath.withCString(encodedAs: UTF16.self) { SetFileAttributesW($0, DWORD(FILE_ATTRIBUTE_READONLY)) })
        defer { _ = file.nativePath.withCString(encodedAs: UTF16.self) { SetFileAttributesW($0, DWORD(FILE_ATTRIBUTE_NORMAL)) } }
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
        #endif
        let replacement = Data("replacement".utf8)
        #expect(throws: PortableProfileError.self) { try AttachedFileWriter.replace(replacement, file, true) {} }
        #expect(try Data(contentsOf: file) == original)
        #if os(Windows)
        try #require(file.nativePath.withCString(encodedAs: UTF16.self) { SetFileAttributesW($0, DWORD(FILE_ATTRIBUTE_NORMAL)) })
        let linkedOK = linked.nativePath.withCString(encodedAs: UTF16.self) { newPath in
            file.nativePath.withCString(encodedAs: UTF16.self) { CreateHardLinkW(newPath, $0, nil) }
        }
        try #require(linkedOK)
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try FileManager.default.linkItem(at: file, to: linked)
        #endif
        #expect(throws: PortableProfileError.self) { try AttachedFileWriter.replace(replacement, file, true) {} }
        #expect(try Data(contentsOf: file) == original)
        #expect(try Data(contentsOf: linked) == original)
    }

    #if os(Linux)
    @Test("A replacement keeps the file's ACL, including when its parent grants access to a different user")
    func accessListKept() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("workstation.json")
        try Data("existing".utf8).write(to: file)
        let originalACL = Self.acl(userID: 12345)
        let parentACL = Self.acl(userID: 12346)
        try #require(originalACL.withUnsafeBytes { setxattr(file.path, "system.posix_acl_access", $0.baseAddress, $0.count, 0) } == 0)
        try #require(parentACL.withUnsafeBytes { setxattr(folder.path, "system.posix_acl_default", $0.baseAddress, $0.count, 0) } == 0)

        let replacement = Data("replacement".utf8)
        try AttachedFileWriter.replace(replacement, file, true) {
            let stage = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix(".ssm-profile-") })
            #expect(getxattr(stage.path, "system.posix_acl_access", nil, 0) < 0)
            #expect(errno == ENODATA)
        }
        var savedACL = Data(count: originalACL.count)
        let length = savedACL.withUnsafeMutableBytes { getxattr(file.path, "system.posix_acl_access", $0.baseAddress, $0.count) }
        #expect(length == originalACL.count)
        #expect(savedACL == originalACL)
        #expect(try Data(contentsOf: file) == replacement)
    }

    private static func acl(userID: UInt32) -> Data {
        // Linux's ACL xattr stores a version, then entries with a tag, permissions and optional ID.
        var data = Data([2, 0, 0, 0])
        let entries: [(UInt8, UInt8, UInt32)] = [
            (1, 6, .max), (2, 4, userID), (4, 0, .max), (16, 4, .max), (32, 0, .max),
        ]
        for (tag, mode, id) in entries {
            data.append(contentsOf: [tag, 0, mode, 0])
            withUnsafeBytes(of: id.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
    #endif

    @Test("An outside write while a save is staged is kept", arguments: [false, true])
    func outsideWriteWhileStaged(existing: Bool) throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("workstation.json")
        let files = PortableProfileFiles(replace: AttachedFileWriter.replace)
        var profile = HelperCommandTests.configured()
        let document = try PortableProfileDocument(profile: profile)
        let revision = existing ? try files.save(document, to: file, expected: nil, beforeCommit: {}) : nil
        profile.name = "Outside edit"
        let edited = try ProfileDocumentCodec.write(PortableProfileDocument(profile: profile), format: .json)
        #expect(throws: PortableProfileError.conflict) {
            _ = try files.save(document, to: file, expected: revision, beforeCommit: {
                try edited.write(to: file, options: .atomic)
            })
        }
        #expect(try Data(contentsOf: file) == edited)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["workstation.json"])
    }

    #if !os(Windows)
    @Test("Saving through a symbolic link leaves the link and its target untouched")
    func symbolicLinkIsRefused() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("workstation.json")
        let linked = folder.appendingPathComponent("linked.json")
        let original = Data("existing".utf8)
        try original.write(to: file)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: file)
        #expect(throws: PortableProfileError.self) { try AttachedFileWriter.replace(Data("replacement".utf8), linked, true) {} }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: linked.path) == file.path)
        #expect(try Data(contentsOf: file) == original)
    }

    @Test("Saving keeps the file's own mode")
    func modeKept() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("workstation.json")
        let files = PortableProfileFiles(replace: AttachedFileWriter.replace)
        let document = try PortableProfileDocument(profile: HelperCommandTests.configured())
        let first = try files.save(document, to: file, expected: nil, beforeCommit: {})
        #expect((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) == 0o600)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let revision = try #require(try files.existingRevision(file))
        _ = try files.save(document, to: file, expected: revision, beforeCommit: {})
        #expect((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) == 0o644)
        _ = first
    }
    #endif
}
