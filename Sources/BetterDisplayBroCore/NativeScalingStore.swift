import CryptoKit
import CoreFoundation
import Foundation
import Darwin

/// Used only by the one-shot authorized installer. Production is anchored at
/// /Library; tests inject an isolated temporary root. Every descendant is opened
/// relative to a verified descriptor, without following symbolic links.
public final class NativeScalingStore {
    private struct Record: Codable {
        let schema: Int
        let vendorID: UInt32
        let productID: UInt32
        let original: Data?
        let originalPermissions: UInt16
        let originalGroup: UInt32
        var acceptedDigests: Set<String>
    }
    private let baseURL: URL
    private let owner: uid_t
    private let injectedPreference: (any ActivationPreference)?
    private let beforeOverridePublication: (() throws -> Void)?
    private let afterOverrideClaim: (() throws -> Void)?
    public init(libraryRoot: URL = URL(fileURLWithPath: "/Library"), expectedOwner: uid_t = 0) {
        baseURL = libraryRoot; owner = expectedOwner; injectedPreference = nil; beforeOverridePublication = nil; afterOverrideClaim = nil
    }

    init(libraryRoot: URL, expectedOwner: uid_t, preference: (any ActivationPreference)?,
         afterOverrideClaim: (() throws -> Void)? = nil, beforeOverridePublication: (() throws -> Void)? = nil) {
        baseURL = libraryRoot; owner = expectedOwner; injectedPreference = preference
        self.beforeOverridePublication = beforeOverridePublication
        self.afterOverrideClaim = afterOverrideClaim
    }

    public func apply(_ request: NativeScalingRequest) throws {
        try request.validate()
        let base = try Directory(path: baseURL.path, owner: owner)
        let state = try base.descendant(["Application Support", "BetterDisplayBro", "DisplayOverrides"], create: true)
        let lock = openat(state.fd, "operation.lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw posixError() }
        defer { close(lock) }
        try verifyFile(lock, owner: owner)
        while flock(lock, LOCK_EX) != 0 { if errno != EINTR { throw posixError() } }
        defer { flock(lock, LOCK_UN) }
        let overrides = try base.descendant(["Displays", "Contents", "Resources", "Overrides", request.vendorDirectory], create: request.action == .install)
        let saved = try state.read(request.recordFile)
        let priorRecord = try saved.map { try JSONDecoder().decode(Record.self, from: $0) }
        if let priorRecord {
            guard priorRecord.schema == 1, priorRecord.vendorID == request.vendorID,
                  priorRecord.productID == request.productID else { throw NativeScalingError.changedOverride }
        }
        try overrides.recoverDisplaced(request.productFile, hasRecord: priorRecord != nil, accepted: { previous, visible in
            guard let priorRecord else { return false }
            return previous.permissions == priorRecord.originalPermissions && previous.group == priorRecord.originalGroup
                && visible.permissions == priorRecord.originalPermissions && visible.group == priorRecord.originalGroup
                && priorRecord.acceptedDigests.contains(self.digest(previous.data))
                && priorRecord.acceptedDigests.contains(self.digest(visible.data))
        })
        let currentFile = try overrides.image(request.productFile)
        let current = currentFile?.data
        var record: Record
        if let priorRecord {
            record = priorRecord
            guard record.schema == 1, record.vendorID == request.vendorID, record.productID == request.productID,
                  record.originalPermissions & 0o022 == 0, record.originalPermissions & ~0o777 == 0,
                  currentFile.map({ $0.permissions == record.originalPermissions && $0.group == record.originalGroup }) != false,
                  record.acceptedDigests.contains(digest(current)) else { throw NativeScalingError.changedOverride }
            // Validate an existing backup as well as the current file before it
            // can be used by an update. Restore retains its exact original bytes.
            if let original = record.original {
                _ = try NativeScalingRequest(action: .install, vendorID: request.vendorID,
                    productID: request.productID, resolutions: [ScaledResolution(width: 640, height: 480)])
                    .overrideData(preserving: original)
            }
        } else {
            guard request.action == .install else { throw NativeScalingError.missingBackup }
            record = Record(schema: 1, vendorID: request.vendorID, productID: request.productID,
                            original: current, originalPermissions: currentFile?.permissions ?? 0o644,
                            originalGroup: currentFile?.group ?? getegid(),
                            acceptedDigests: [digest(current)])
        }

        // Select the live preference service by directory identity so a second
        // spelling of the system Library cannot select the fixture file writer.
        let preference: (any ActivationPreference)? = try base.isSystemLibrary() ? WindowServerPreference() : injectedPreference
        let activation = ResolutionActivation(base: base, state: state, preference: preference)
        if request.action == .install {
            let installed = try request.overrideData(preserving: record.original)
            record.acceptedDigests.formUnion([digest(current), digest(installed)])
            // Save original bytes and both sides of the pending atomic rename
            // first. An interrupted install can be retried or restored.
            try state.write(try JSONEncoder().encode(record), to: request.recordFile, permissions: 0o600)
            // The durable model backup exists before the shared activation key
            // changes. An interrupted operation can always be explicitly restored.
            try activation.install(model: request.recordFile)
            try overrides.publishOverride(installed, named: request.productFile, replacing: currentFile,
                permissions: mode_t(record.originalPermissions), group: record.originalGroup, beforePublication: beforeOverridePublication, afterClaim: afterOverrideClaim)
            record.acceptedDigests = [digest(installed)]
            // The already durable record is sufficient for recovery if this
            // optional final compaction fails (for example on a full disk).
            try? state.write(try JSONEncoder().encode(record), to: request.recordFile, permissions: 0o600)
        } else {
            try activation.validateRestoration(model: request.recordFile)
            record.acceptedDigests.insert(digest(record.original))
            try state.write(try JSONEncoder().encode(record), to: request.recordFile, permissions: 0o600)
            try overrides.publishOverride(record.original, named: request.productFile, replacing: currentFile,
                permissions: mode_t(record.originalPermissions), group: record.originalGroup, beforePublication: beforeOverridePublication, afterClaim: afterOverrideClaim)
            try activation.restore(model: request.recordFile)
            try state.remove(request.recordFile)
        }
    }

    private func digest(_ data: Data?) -> String {
        guard let data else { return "absent" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

protocol ActivationPreference {
    func read() throws -> Any?
    func set(_ value: Any?) throws
}

/// All users on this Mac. Core Foundation publishes only the key supplied to
/// SetValue, preserving unrelated keys published concurrently by WindowServer.
private struct WindowServerPreference: ActivationPreference {
    private let domain = "com.apple.windowserver" as CFString
    private var key: CFString { ResolutionActivation.key as CFString }

    private func synchronize() throws {
        guard CFPreferencesSynchronize(domain, kCFPreferencesAnyUser, kCFPreferencesCurrentHost) else {
            throw NSError(domain: "BetterDisplayBroScaling", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "macOS could not synchronize the WindowServer preference. The recovery record is available for retry."])
        }
    }

    func read() throws -> Any? {
        try synchronize()
        return CFPreferencesCopyValue(key, domain, kCFPreferencesAnyUser, kCFPreferencesCurrentHost)
    }

    func set(_ value: Any?) throws {
        CFPreferencesSetValue(key, value.map { $0 as AnyObject }, domain, kCFPreferencesAnyUser, kCFPreferencesCurrentHost)
        try synchronize()
    }
}

/// WindowServer's activation flag is shared by display models. Keep its prior
/// value until the last model is restored, and merge only this one key so later
/// unrelated preferences survive. All paths use the installer's secure I/O.
private struct ResolutionActivation {
    private struct Record: Codable {
        let schema: Int
        let originalSetting: Data
        let originalFileExisted: Bool
        var models: Set<String>
    }
    private static let recordName = "resolution-activation.json"
    private static let preferenceName = "com.apple.windowserver.plist"
    static let key = "DisplayResolutionEnabled"
    let base: Directory
    let state: Directory
    let preference: (any ActivationPreference)?

    private func load() throws -> Record? {
        guard let data = try state.read(Self.recordName) else { return nil }
        let record = try JSONDecoder().decode(Record.self, from: data)
        guard record.schema == 1, !record.models.isEmpty, record.models.count <= 1024,
              record.models.allSatisfy({ $0.hasPrefix("DisplayVendorID-") && $0.hasSuffix(".json") && !$0.contains("/") }),
              try dictionary(record.originalSetting).keys.allSatisfy({ $0 == Self.key }) else {
            throw NativeScalingError.changedOverride
        }
        return record
    }

    private func dictionary(_ data: Data?) throws -> [String: Any] {
        guard let data else { return [:] }
        guard let result = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw NativeScalingError.conflictingOverride
        }
        return result
    }

    private func setting(in preferences: [String: Any]) -> [String: Any] {
        preferences[Self.key].map { [Self.key: $0] } ?? [:]
    }

    private func sameSetting(_ left: [String: Any], _ right: [String: Any]) -> Bool {
        guard let lhs = left[Self.key], let rhs = right[Self.key] else {
            return left[Self.key] == nil && right[Self.key] == nil
        }
        // NSNumber equality alone would merge the Boolean true and integer 1.
        return CFGetTypeID(lhs as CFTypeRef) == CFGetTypeID(rhs as CFTypeRef)
            && NSDictionary(dictionary: left).isEqual(to: right)
    }

    private func checkedPreferences(in directory: Directory) throws -> Data? {
        let bytes = try directory.read(Self.preferenceName)
        if let preference {
            let stored = try setting(in: dictionary(bytes))
            let live = try preference.read().map { [Self.key: $0] } ?? [:]
            guard sameSetting(stored, live) else { throw NativeScalingError.changedOverride }
        }
        return bytes
    }

    private func accepts(_ preferences: [String: Any], record: Record) throws -> Bool {
        let current = setting(in: preferences)
        let original = try dictionary(record.originalSetting)
        return sameSetting(current, [Self.key: true]) || sameSetting(current, original)
    }

    func install(model: String) throws {
        let preferences = try base.descendant(["Preferences"], create: true)
        let original = try checkedPreferences(in: preferences)
        var values = try dictionary(original)
        var record: Record
        if let existing = try load() {
            guard try accepts(values, record: existing) else { throw NativeScalingError.changedOverride }
            record = existing
        } else {
            record = Record(schema: 1,
                originalSetting: try PropertyListSerialization.data(fromPropertyList: setting(in: values), format: .binary, options: 0),
                originalFileExisted: original != nil, models: [])
        }
        record.models.insert(model)
        // Save the old key and membership before publishing its new value.
        try state.write(try JSONEncoder().encode(record), to: Self.recordName, permissions: 0o600)
        values[Self.key] = true
        try write(values, replacing: original, in: preferences)
    }

    func validateRestoration(model: String) throws {
        guard let record = try load(), record.models.contains(model) else { return }
        let preferences = try base.descendant(["Preferences"], create: false)
        guard try accepts(dictionary(checkedPreferences(in: preferences)), record: record) else {
            throw NativeScalingError.changedOverride
        }
    }

    func restore(model: String) throws {
        guard var record = try load(), record.models.contains(model) else { return }
        if record.models.count > 1 {
            record.models.remove(model)
            try state.write(try JSONEncoder().encode(record), to: Self.recordName, permissions: 0o600)
            return
        }
        let preferences = try base.descendant(["Preferences"], create: false)
        let original = try checkedPreferences(in: preferences)
        var values = try dictionary(original)
        guard try accepts(values, record: record) else { throw NativeScalingError.changedOverride }
        values[Self.key] = try dictionary(record.originalSetting)[Self.key]
        if preference == nil && !record.originalFileExisted && values.isEmpty {
            guard try preferences.read(Self.preferenceName) == original else { throw NativeScalingError.changedOverride }
            try preferences.remove(Self.preferenceName)
        } else {
            try write(values, replacing: original, in: preferences)
        }
        // If publication was interrupted, the saved original value is also an
        // accepted state. Retrying restoration remains idempotent.
        try state.remove(Self.recordName)
    }

    private func write(_ values: [String: Any], replacing original: Data?, in directory: Directory) throws {
        if let preference {
            let before = try setting(in: dictionary(original))
            let current = try setting(in: dictionary(checkedPreferences(in: directory)))
            guard sameSetting(before, current) else { throw NativeScalingError.changedOverride }
            let desired = setting(in: values)
            if !sameSetting(current, desired) {
                try preference.set(values[Self.key])
            }
            let verified = try setting(in: dictionary(checkedPreferences(in: directory)))
            guard sameSetting(desired, verified) else { throw NativeScalingError.changedOverride }
            return
        }
        // Standalone library roots (including unit-test fixtures) have no
        // cfprefsd domain. Only these roots use isolated regular files.
        let attributes = try directory.attributes(Self.preferenceName)
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        guard try directory.read(Self.preferenceName) == original else { throw NativeScalingError.changedOverride }
        try directory.write(data, to: Self.preferenceName, permissions: mode_t(attributes?.permissions ?? 0o644), group: attributes?.group)
    }
}

private struct OverrideFile: Equatable {
    let data: Data
    let permissions: UInt16
    let group: UInt32
    let device: dev_t
    let inode: ino_t
}

private final class Directory {
    private(set) var fd: Int32
    let owner: uid_t

    init(path: String, owner: uid_t) throws {
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw posixError() }
        self.fd = descriptor; self.owner = owner
        do { try verify() } catch { self.fd = -1; close(descriptor); throw error }
    }
    private init(fd: Int32, owner: uid_t) throws {
        self.fd = fd; self.owner = owner
        do { try verify() } catch { self.fd = -1; close(fd); throw error }
    }
    deinit { if fd >= 0 { close(fd) } }

    private func verify() throws {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == owner, info.st_mode & 0o022 == 0 else { throw NativeScalingError.unsafeFile }
        try verifyACL(fd, directory: true)
    }

    func isSystemLibrary() throws -> Bool {
        var system = stat(), current = stat()
        guard stat("/Library", &system) == 0, fstat(fd, &current) == 0 else { throw posixError() }
        return system.st_dev == current.st_dev && system.st_ino == current.st_ino
    }

    func descendant(_ components: [String], create: Bool) throws -> Directory {
        var current = try Directory(fd: dup(fd), owner: owner)
        for component in components {
            guard !component.isEmpty, !component.contains("/"), component != ".", component != ".." else { throw NativeScalingError.unsafeFile }
            var next = openat(current.fd, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if next < 0, errno == ENOENT, create {
                guard mkdirat(current.fd, component, 0o755) == 0 || errno == EEXIST else { throw posixError() }
                next = openat(current.fd, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            }
            guard next >= 0 else { throw posixError() }
            current = try Directory(fd: next, owner: owner)
        }
        return current
    }

    func read(_ name: String) throws -> Data? { try image(name)?.data }

    func image(_ name: String) throws -> OverrideFile? {
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if file < 0, errno == ENOENT { return nil }
        guard file >= 0 else { throw posixError() }
        defer { close(file) }
        try verifyFile(file, owner: owner)
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = Darwin.read(file, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw posixError() }
            if count == 0 {
                var info = stat()
                guard fstat(file, &info) == 0 else { throw posixError() }
                return OverrideFile(data: result, permissions: UInt16(info.st_mode & 0o777), group: info.st_gid,
                                    device: info.st_dev, inode: info.st_ino)
            }
            guard result.count + count <= 1_048_576 else { throw NativeScalingError.unsafeFile }
            result.append(contentsOf: buffer.prefix(count))
        }
    }

    func attributes(_ name: String) throws -> (permissions: UInt16, group: UInt32)? {
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if file < 0, errno == ENOENT { return nil }
        guard file >= 0 else { throw posixError() }
        defer { close(file) }
        try verifyFile(file, owner: owner)
        var info = stat()
        guard fstat(file, &info) == 0 else { throw posixError() }
        return (UInt16(info.st_mode & 0o777), info.st_gid)
    }

    private func withStagedFile(_ data: Data, permissions: mode_t, group: gid_t?,
                                publish: (String) throws -> Void) throws {
        guard data.count <= 1_048_576 else { throw NativeScalingError.unsafeFile }
        let temporary = ".betterdisplaybro-\(UUID().uuidString)"
        let file = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, permissions)
        guard file >= 0 else { throw posixError() }
        defer { close(file); unlinkat(fd, temporary, 0) }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw posixError() }
                offset += count
            }
        }
        if let group { guard fchown(file, owner, group) == 0 else { throw posixError() } }
        guard fchmod(file, permissions) == 0 else { throw posixError() }
        try verifyFile(file, owner: owner)
        guard fsync(file) == 0 else { throw posixError() }
        try publish(temporary)
    }

    func write(_ data: Data, to name: String, permissions: mode_t, group: gid_t? = nil) throws {
        try withStagedFile(data, permissions: permissions, group: group) { temporary in
            guard renameat(fd, temporary, fd, name) == 0, fsync(fd) == 0 else { throw posixError() }
        }
    }

    private func moveExclusively(_ source: String, to destination: String) throws {
        guard renameatx_np(fd, source, fd, destination, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST || errno == ENOENT { throw NativeScalingError.changedOverride }
            throw posixError()
        }
        guard fsync(fd) == 0 else { throw posixError() }
    }

    private func present(_ name: String) throws -> Bool {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        if errno == ENOENT { return false }
        throw posixError()
    }

    // The held entry belongs to this model's journal. An interrupted move
    // returns it to an empty destination, or removes a verified prior version
    // once publication of a journaled successor has been observed.
    func recoverDisplaced(_ name: String, hasRecord: Bool, accepted: (OverrideFile, OverrideFile) -> Bool) throws {
        // A replacement swaps two published names atomically. Before and after
        // that swap the named entries are exactly the journaled pair.
        let swap = ".betterdisplaybro-swap-" + name
        if try present(swap) {
            guard hasRecord, let staged = try image(swap), let visible = try image(name), accepted(staged, visible) else {
                throw NativeScalingError.displacedOverride(swap)
            }
            try remove(swap)
        }
        let held = ".betterdisplaybro-held-" + name
        guard try present(held) else { return }
        guard hasRecord else { throw NativeScalingError.displacedOverride(held) }
        if try !present(name) {
            try moveExclusively(held, to: name)
            return
        }
        guard let previous = try image(held), let visible = try image(name), accepted(previous, visible) else {
            throw NativeScalingError.displacedOverride(held)
        }
        try remove(held)
    }

    private func exchange(_ left: String, _ right: String) throws {
        guard renameatx_np(fd, left, fd, right, UInt32(RENAME_SWAP)) == 0 else {
            if errno == ENOENT { throw NativeScalingError.changedOverride }
            throw posixError()
        }
    }

    /// Replace an existing entry in one atomic exchange. Verify the version
    /// actually displaced, returning it if another publisher won the race.
    /// A second concurrent publication is retained under the journaled name.
    private func replace(_ name: String, expected: OverrideFile, staged: String, afterClaim: (() throws -> Void)?) throws {
        let swap = ".betterdisplaybro-swap-" + name
        guard let proposed = try image(staged) else { throw NativeScalingError.unsafeFile }
        try moveExclusively(staged, to: swap)
        do { try exchange(swap, name) }
        catch {
            try remove(swap)
            throw error
        }
        guard fsync(fd) == 0 else { throw posixError() }
        try afterClaim?()
        do {
            guard try image(swap) == expected else { throw NativeScalingError.changedOverride }
        } catch {
            do {
                guard try image(name) == proposed else { throw NativeScalingError.displacedOverride(swap) }
                try exchange(swap, name)
                guard fsync(fd) == 0 else { throw posixError() }
                guard try image(swap) == proposed else { throw NativeScalingError.displacedOverride(swap) }
                try remove(swap)
            } catch { throw NativeScalingError.displacedOverride(swap) }
            throw error
        }
        guard try image(name) == proposed else { throw NativeScalingError.displacedOverride(swap) }
        try remove(swap)
    }

    func publishOverride(_ replacement: Data?, named name: String, replacing expected: OverrideFile?,
                         permissions: mode_t, group: gid_t, beforePublication: (() throws -> Void)?, afterClaim: (() throws -> Void)?) throws {
        if let replacement {
            try withStagedFile(replacement, permissions: permissions, group: group) { staged in
                try beforePublication?()
                if let expected { try replace(name, expected: expected, staged: staged, afterClaim: afterClaim) }
                else { try moveExclusively(staged, to: name) }
            }
            return
        }
        try beforePublication?()
        guard let expected else {
            if try present(name) { throw NativeScalingError.changedOverride }
            return
        }
        // Removal claims the live entry by move. Its bytes/identity are checked
        // at the held name before unlink, and no competing entry is overwritten.
        let held = ".betterdisplaybro-held-" + name
        try moveExclusively(name, to: held)
        try afterClaim?()
        do {
            guard try image(held) == expected else { throw NativeScalingError.changedOverride }
            guard try !present(name) else { throw NativeScalingError.changedOverride }
        } catch {
            do { try moveExclusively(held, to: name) }
            catch { throw NativeScalingError.displacedOverride(held) }
            throw error
        }
        try remove(held)
    }

    func remove(_ name: String) throws {
        guard unlinkat(fd, name, 0) == 0 || errno == ENOENT else { throw posixError() }
        guard fsync(fd) == 0 else { throw posixError() }
    }
}

private func verifyFile(_ fd: Int32, owner: uid_t) throws {
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
          info.st_uid == owner, info.st_mode & 0o022 == 0, info.st_size <= 1_048_576 else { throw NativeScalingError.unsafeFile }
    try verifyACL(fd, directory: false)
}

/// Reject delegated writes on directory ancestors. Files with any ACL are
/// preserved untouched because the legacy backup records only POSIX metadata.
func verifyACL(_ fd: Int32, directory: Bool) throws {
    guard let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else {
        if errno == ENOENT { return } // Darwin reports an absent extended ACL this way.
        throw posixError()
    }
    defer { acl_free(UnsafeMutableRawPointer(acl)) }
    var entry: acl_entry_t?
    var selector = ACL_FIRST_ENTRY
    while acl_get_entry(acl, Int32(selector.rawValue), &entry) == 0 {
        guard directory, let entry else { throw NativeScalingError.unsafeFile }
        var tag = ACL_UNDEFINED_TAG
        guard acl_get_tag_type(entry, &tag) == 0 else { throw posixError() }
        if tag != ACL_EXTENDED_DENY {
            var permissions: acl_permset_t?
            guard tag == ACL_EXTENDED_ALLOW, acl_get_permset(entry, &permissions) == 0 else { throw NativeScalingError.unsafeFile }
            for right in [ACL_WRITE_DATA, ACL_APPEND_DATA, ACL_DELETE, ACL_DELETE_CHILD, ACL_WRITE_ATTRIBUTES,
                          ACL_WRITE_EXTATTRIBUTES, ACL_WRITE_SECURITY, ACL_CHANGE_OWNER] {
                guard acl_get_perm_np(permissions, right) == 0 else { throw NativeScalingError.unsafeFile }
            }
        }
        selector = ACL_NEXT_ENTRY
    }
    guard errno == EINVAL else { throw posixError() }
}

private func posixError() -> Error { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
