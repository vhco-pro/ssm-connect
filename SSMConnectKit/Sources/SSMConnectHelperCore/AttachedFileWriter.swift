import Foundation
import SSMConnectDomain
#if os(Windows)
import SSMConnectWorkflow
import WinSDK
#elseif os(Linux)
import CLinuxXattrs
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Stages attached profiles with owner-only access. Replacing a file retains its access rules.
package enum AttachedFileWriter {
    package enum Failure: Error { case write(Int32) }
    private static let unsafeFile = PortableProfileError.invalid(
        "The attached file must be a writable, regular file with no other links. Save a local copy to keep your changes.")
    private static let unsafePermissions = PortableProfileError.invalid(
        "SSM Connect could not preserve this attached file’s access permissions. Save a local copy to keep your changes.")

    package static func replace(_ data: Data, _ url: URL, _ replacing: Bool, _ beforeCommit: () throws -> Void) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".ssm-profile-" + UUID().uuidString)
        #if os(Windows)
        let target = url.nativePath
        let original = replacing ? try fileInformation(target) : nil
        try WindowsPrivateFiles.write(data, to: temporary, createParent: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try beforeCommit()
        if let original {
            let current = try fileInformation(target)
            guard current.dwVolumeSerialNumber == original.dwVolumeSerialNumber,
                  current.nFileIndexHigh == original.nFileIndexHigh, current.nFileIndexLow == original.nFileIndexLow else {
                throw PortableProfileError.conflict
            }
            try replaceWindowsFile(at: url, with: temporary)
            return
        }
        let replaced = target.withCString(encodedAs: UTF16.self) { targetPath in
            temporary.nativePath.withCString(encodedAs: UTF16.self) { sourcePath in
                MoveFileExW(sourcePath, targetPath, DWORD(MOVEFILE_WRITE_THROUGH))
            }
        }
        guard replaced else {
            let error = GetLastError()
            if error == DWORD(ERROR_FILE_EXISTS) || error == DWORD(ERROR_ALREADY_EXISTS) { throw PortableProfileError.conflict }
            throw Failure.write(Int32(bitPattern: error))
        }
        #else
        let original = replacing ? open(url.path, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) : -1
        if replacing && original < 0 { throw unsafeFile }
        defer { if original >= 0 { close(original) } }
        var metadata = stat()
        if replacing {
            guard fstat(original, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_nlink == 1, metadata.st_mode & 0o200 != 0,
                  metadata.st_mode & 0o7000 == 0 else { throw unsafeFile }
            guard metadata.st_uid == geteuid() else { throw unsafePermissions }
        }
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Failure.write(errno) }
        defer {
            close(descriptor)
            unlink(temporary.path)
        }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = write(descriptor, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Failure.write(errno) }
                offset += count
            }
        }
        #if os(Linux)
        // A parent directory may pass a named ACL down even when mode 0600 masks its grants.
        guard fremovexattr(descriptor, accessACL) == 0 || errno == ENODATA || errno == ENOTSUP else {
            throw unsafePermissions
        }
        #endif
        try beforeCommit()
        if replacing {
            var current = stat()
            guard lstat(url.path, &current) == 0, current.st_ino == metadata.st_ino, current.st_dev == metadata.st_dev,
                  current.st_nlink == 1, current.st_uid == metadata.st_uid, current.st_gid == metadata.st_gid,
                  current.st_mode == metadata.st_mode else { throw PortableProfileError.conflict }
            var staged = stat()
            guard fstat(descriptor, &staged) == 0,
                  staged.st_gid == metadata.st_gid || fchown(descriptor, metadata.st_uid, metadata.st_gid) == 0 else {
                throw unsafePermissions
            }
            #if os(Linux)
            let copiedACL = try copyAccessACL(from: original, to: descriptor)
            #else
            let copiedACL = false
            #endif
            // An extended ACL supplies the permission bits. chmod first would interpret the ACL's
            // mask as the owning group's access for the staged file.
            if !copiedACL, fchmod(descriptor, metadata.st_mode & 0o777) != 0 { throw unsafePermissions }
        } else if fchmod(descriptor, 0o600) != 0 {
            throw unsafePermissions
        }
        guard fsync(descriptor) == 0 else { throw Failure.write(errno) }
        if replacing {
            guard rename(temporary.path, url.path) == 0 else { throw Failure.write(errno) }
        } else if link(temporary.path, url.path) != 0 {
            if errno == EEXIST { throw PortableProfileError.conflict }
            throw Failure.write(errno)
        }
        #endif
    }

    #if os(Windows)
    private static func replaceWindowsFile(at url: URL, with staged: URL) throws {
        let backup = staged.appendingPathExtension("original")
        let replaced = url.nativePath.withCString(encodedAs: UTF16.self) { target in
            staged.nativePath.withCString(encodedAs: UTF16.self) { source in
                backup.nativePath.withCString(encodedAs: UTF16.self) { original in
                    ReplaceFileW(target, source, original, 0, nil, nil)
                }
            }
        }
        if replaced {
            try? FileManager.default.removeItem(at: backup)
            return
        }
        let error = GetLastError()
        if error == DWORD(ERROR_UNABLE_TO_MOVE_REPLACEMENT_2) {
            // Windows has moved the original to the backup name. Restore it only if the
            // destination is still free, so a concurrent writer keeps their file.
            let restored = backup.nativePath.withCString(encodedAs: UTF16.self) { original in
                url.nativePath.withCString(encodedAs: UTF16.self) { target in
                    MoveFileExW(original, target, DWORD(MOVEFILE_WRITE_THROUGH))
                }
            }
            guard restored else {
                throw PortableProfileError.invalid("The original profile is beside the attached file as \(backup.lastPathComponent).")
            }
        }
        if error == DWORD(ERROR_ACCESS_DENIED) { throw unsafePermissions }
        throw Failure.write(Int32(bitPattern: error))
    }

    private static func fileInformation(_ path: String) throws -> BY_HANDLE_FILE_INFORMATION {
        let handle = path.withCString(encodedAs: UTF16.self) {
            CreateFileW($0, DWORD(FILE_READ_ATTRIBUTES) | DWORD(FILE_WRITE_DATA) | DWORD(READ_CONTROL),
                        DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE),
                        nil, DWORD(OPEN_EXISTING), DWORD(FILE_FLAG_OPEN_REPARSE_POINT), nil)
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { throw unsafeFile }
        defer { CloseHandle(handle) }
        var information = BY_HANDLE_FILE_INFORMATION()
        let forbidden = DWORD(FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_READONLY | FILE_ATTRIBUTE_DIRECTORY)
        guard GetFileInformationByHandle(handle, &information), information.nNumberOfLinks == 1,
              information.dwFileAttributes & forbidden == 0 else { throw unsafeFile }
        guard WindowsPrivateFiles.isOwnedByCurrentUser(handle) else { throw unsafePermissions }
        return information
    }
    #elseif os(Linux)
    private static let accessACL = "system.posix_acl_access"

    private static func copyAccessACL(from source: Int32, to target: Int32) throws -> Bool {
        let size = fgetxattr(source, accessACL, nil, 0)
        if size < 0, errno == ENODATA || errno == ENOTSUP { return false }
        guard size > 0 else { throw unsafePermissions }
        var acl = Data(count: size)
        let count = acl.withUnsafeMutableBytes { fgetxattr(source, accessACL, $0.baseAddress, $0.count) }
        guard count == size,
              acl.withUnsafeBytes({ fsetxattr(target, accessACL, $0.baseAddress, $0.count, 0) }) == 0 else {
            throw unsafePermissions
        }
        return true
    }
    #endif
}
