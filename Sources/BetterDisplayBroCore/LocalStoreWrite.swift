import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Serializes cooperating local app instances without requiring a file-provider
/// daemon. The separate lock inode remains stable when atomic writes replace JSON.
enum LocalStoreWrite {
    static func coordinate<Value>(at url: URL, _ operation: () throws -> Value) throws -> Value {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lockURL = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw posixError(lockURL) }
        defer { _ = close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else { throw posixError(lockURL) }
        }
        defer { _ = flock(descriptor, LOCK_UN) }
        return try operation()
    }

    private static func posixError(_ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
