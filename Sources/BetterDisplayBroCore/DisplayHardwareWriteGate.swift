import Foundation

/// Orders actual DDC writes against display configuration without waiting on
/// the main thread for a possibly slow monitor. Each queued write carries the
/// generation from the user's action, so it cannot outlive a preview.
public final class DisplayHardwareWriteGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation = UUID()
    private var configuration: UUID?
    private var previewBlocked = false
    private var activeWrites = 0

    public init() {}

    public struct WritePermit: Sendable {
        fileprivate let gate: DisplayHardwareWriteGate
        fileprivate let generation: UUID

        public func perform<T>(_ write: () throws -> T) throws -> T {
            try gate.beginWrite(generation)
            defer { gate.lock.withLock { gate.activeWrites -= 1 } }
            return try write()
        }
    }

    public struct Reservation: Sendable {
        fileprivate let gate: DisplayHardwareWriteGate
        fileprivate let id: UUID

        public func release() {
            gate.lock.withLock {
                if gate.configuration == id { gate.configuration = nil }
            }
        }
    }

    public func writePermit() -> WritePermit? {
        lock.withLock {
            guard !previewBlocked, configuration == nil else { return nil }
            return WritePermit(gate: self, generation: generation)
        }
    }

    public func reserveConfiguration() -> Reservation? {
        lock.withLock {
            guard activeWrites == 0, configuration == nil else { return nil }
            let id = UUID()
            generation = id
            configuration = id
            return Reservation(gate: self, id: id)
        }
    }

    public func setPreviewBlocked(_ blocked: Bool) {
        lock.withLock {
            if blocked && !previewBlocked { generation = UUID() }
            previewBlocked = blocked
        }
    }

    private func beginWrite(_ permitGeneration: UUID) throws {
        try lock.withLock {
            guard !previewBlocked, configuration == nil, permitGeneration == generation else { throw CancellationError() }
            activeWrites += 1
        }
    }
}
