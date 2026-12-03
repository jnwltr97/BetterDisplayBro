import Foundation

/// Pure preview state. The caller performs writes and supplies fresh native
/// readback; failed restoration retains the original selection for retry.
public struct ConnectionColorPreview: Sendable {
    public enum Phase: Equatable, Sendable {
        case previewing, restorationRequired, kept, restored
    }

    public let selection: ConnectionColorSelection
    public private(set) var phase: Phase = .previewing
    private var countdown: DisplayPreviewTransaction<Bool>

    public var token: UUID { countdown.token }
    public var secondsRemaining: Int { countdown.secondsRemaining }
    public var isActive: Bool { phase == .previewing }
    public var requiresRollback: Bool { phase == .restorationRequired }

    public init(selection: ConnectionColorSelection, secondsRemaining: Int = 15) {
        self.selection = selection
        countdown = DisplayPreviewTransaction(title: "Output color mode", originalState: true, secondsRemaining: secondsRemaining)
    }

    /// Returns true once, when the monotonic countdown requests restoration.
    @discardableResult
    public mutating func advance(token: UUID, elapsedSeconds: Int = 1) -> Bool {
        guard phase == .previewing, countdown.advance(token: token, elapsedSeconds: elapsedSeconds) == true else { return false }
        phase = .restorationRequired
        return true
    }

    /// Keep is possible only after the target tuple is verified again.
    @discardableResult
    public mutating func confirm(token: UUID, state: ConnectionColorModeState) throws -> Bool {
        guard token == self.token, phase == .previewing else { return false }
        try selection.verifyTarget(in: state)
        guard countdown.confirm(token: token) else { return false }
        phase = .kept
        return true
    }

    /// A write error, explicit Revert, timeout or shutdown can request rollback.
    @discardableResult
    public mutating func requestRollback(token: UUID) -> Bool {
        guard token == self.token, phase == .previewing else { return false }
        _ = countdown.revert()
        phase = .restorationRequired
        return true
    }

    /// A failed write or mismatching readback does not consume recovery state.
    @discardableResult
    public mutating func completeRollback(token: UUID, state: ConnectionColorModeState) throws -> Bool {
        guard token == self.token, phase == .restorationRequired else { return false }
        try selection.verifyRestored(in: state)
        phase = .restored
        return true
    }
}
