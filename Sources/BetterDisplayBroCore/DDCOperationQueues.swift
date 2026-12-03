import Dispatch
import Foundation

/// Serializes complete DDC transactions for each physical registry endpoint.
/// A slow or unresponsive monitor must not hold up unrelated monitors. Entries
/// last only while work is pending, so hot-plugging does not retain old queues.
public final class DDCOperationQueues: @unchecked Sendable {
    private struct Entry {
        let queue: DispatchQueue
        var pending: Int
    }

    private let lock = NSLock()
    private var entries: [UInt64: Entry] = [:]

    public init() {}

    public func enqueue(endpointID: UInt64, _ operation: @escaping @Sendable () -> Void) {
        lock.lock()
        var entry = entries[endpointID] ?? Entry(
            queue: DispatchQueue(label: "BetterDisplayBro.DDC.\(endpointID)", qos: .userInitiated), pending: 0
        )
        entry.pending += 1
        entries[endpointID] = entry
        // Enqueue under the same lock as selection. Concurrent callers for one
        // endpoint cannot select different queues or reorder queue submission.
        entry.queue.async { [self] in
            operation()
            complete(endpointID: endpointID)
        }
        lock.unlock()
    }

    private func complete(endpointID: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = entries[endpointID] else { return }
        entry.pending -= 1
        entries[endpointID] = entry.pending == 0 ? nil : entry
    }
}
