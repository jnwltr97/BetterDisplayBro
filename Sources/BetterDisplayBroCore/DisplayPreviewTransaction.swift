import Foundation

/// Pure countdown and confirmation state for a reversible display change.
/// The caller stores or applies the snapshot; this type never touches hardware.
public struct DisplayPreviewTransaction<Snapshot: Sendable>: Sendable {
    public let token: UUID
    public let title: String
    public private(set) var secondsRemaining: Int
    private var originalState: Snapshot?

    public var isActive: Bool { originalState != nil }

    public init(title: String, originalState: Snapshot, secondsRemaining: Int = 15) {
        token = UUID()
        self.title = title
        self.originalState = originalState
        self.secondsRemaining = max(1, secondsRemaining)
    }

    /// Advances one second. A timer from a different transaction is ignored.
    /// Expiration returns the original state exactly once for restoration.
    public mutating func advance(token: UUID, elapsedSeconds: Int = 1) -> Snapshot? {
        guard self.token == token, originalState != nil else { return nil }
        // The caller supplies monotonic elapsed time, so a sleeping Mac or a busy
        // main thread cannot accidentally extend a potentially unusable preview.
        guard elapsedSeconds > 0 else { return nil }
        secondsRemaining -= min(secondsRemaining, elapsedSeconds)
        guard secondsRemaining == 0 else { return nil }
        return takeOriginalState()
    }

    /// Accepts this change, invalidating restoration and any subsequent ticks.
    @discardableResult
    public mutating func confirm(token: UUID) -> Bool {
        guard self.token == token, originalState != nil else { return false }
        originalState = nil
        secondsRemaining = 0
        return true
    }

    /// Cancels the preview, returning the original state exactly once.
    public mutating func revert() -> Snapshot? {
        secondsRemaining = 0
        return takeOriginalState()
    }

    private mutating func takeOriginalState() -> Snapshot? {
        defer { originalState = nil }
        return originalState
    }
}
