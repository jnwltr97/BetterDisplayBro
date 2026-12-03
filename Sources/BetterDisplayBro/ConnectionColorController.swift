import BetterDisplayBroCore
import Combine
import Foundation

/// Native implementations must revalidate `expected` immediately before the
/// write. Preview writes are app-scoped; Keep and restoration are session-scoped.
@MainActor
protocol ConnectionColorBackend: AnyObject {
    func read(displayUUID: String) throws -> ConnectionColorModeState
    func apply(mode: ConnectionColorMode, expected: ConnectionColorModeState, commit: Bool,
               authorizeCompletion: () throws -> Void) throws
}

/// Owns one reversible output-format change, independently of framebuffer
/// resolution and gamma. Construction and discovery never write to hardware.
@MainActor
final class ConnectionColorController: ObservableObject {
    @Published private(set) var states: [String: ConnectionColorModeState] = [:]
    @Published private(set) var errorMessage: String?
    @Published private(set) var statusMessage: String?
    @Published private(set) var preview: ConnectionColorPreview?

    var onPendingChange: ((PendingDisplayChange?) -> Void)?
    var onError: ((String?) -> Void)?
    var onStatus: ((String?) -> Void)?

    var hasPending: Bool { preview != nil }

    private let backend: any ConnectionColorBackend
    private let previewSeconds: Int
    private let now: () -> ContinuousClock.Instant
    private var previewStarted: ContinuousClock.Instant?
    private var elapsedSeconds = 0
    private var previewDisplayName: String?
    private var countdownTask: Task<Void, Never>?
    private var isShuttingDown = false

    init(backend: any ConnectionColorBackend, previewSeconds: Int = 15,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now }) {
        self.backend = backend
        self.previewSeconds = max(1, previewSeconds)
        self.now = now
    }

    deinit { countdownTask?.cancel() }

    func state(for displayUUID: String) -> ConnectionColorModeState? { states[displayUUID] }

    func refresh(displayUUIDs: [String]) {
        var refreshed: [String: ConnectionColorModeState] = [:]
        for uuid in Set(displayUUIDs) where !uuid.isEmpty {
            do {
                let state = try backend.read(displayUUID: uuid)
                guard state.endpoint.displayUUID == uuid else { throw ConnectionColorError.contextChanged }
                refreshed[uuid] = state
            } catch {
                refreshed[uuid] = ConnectionColorModeState(
                    endpoint: ConnectionColorEndpoint(displayUUID: uuid, endpointID: ""),
                    configurationID: "", currentMode: nil, supportedModes: [],
                    unavailableReason: error.localizedDescription)
            }
        }
        states = refreshed
    }

    @discardableResult
    func apply(displayUUID: String, targetID: String, displayName: String? = nil) -> Bool {
        guard !isShuttingDown else { return false }
        guard !hasPending else {
            setError("Keep or revert the pending output color mode before making another change.")
            return false
        }
        setError(nil)
        setStatus(nil)
        var armedToken: UUID?
        do {
            let initial = try read(displayUUID)
            let selection = try ConnectionColorSelection(state: initial, targetID: targetID)
            let fresh = try read(displayUUID)
            let mode = try selection.modeToApply(in: fresh)
            let transaction = ConnectionColorPreview(selection: selection, secondsRemaining: previewSeconds)
            previewDisplayName = displayName
            armedToken = transaction.token
            arm(transaction)
            try backend.apply(mode: mode, expected: fresh, commit: false) { try self.authorizeCompletion(token: transaction.token) }
            guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
            let applied = try read(displayUUID)
            guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
            try selection.verifyTarget(in: applied)
            setStatus("Previewing \(mode.label). Keep the change before the countdown ends, or it will revert.")
            return true
        } catch {
            let message = "Output color mode could not be applied: \(error.localizedDescription)"
            if let armedToken, preview?.token == armedToken {
                _ = restore(originalFailure: message)
            } else {
                setError(message)
            }
            return false
        }
    }

    @discardableResult
    func keep() -> Bool {
        guard !isShuttingDown, let transaction = preview else { return false }
        guard transaction.isActive else {
            setError("The previous output format has not been restored. Try Revert again.")
            return false
        }
        guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
        do {
            let fresh = try read(transaction.selection.endpoint.displayUUID)
            guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
            try transaction.selection.verifyTarget(in: fresh)
            guard let mode = fresh.currentMode else { throw ConnectionColorError.readbackMismatch }
            try backend.apply(mode: mode, expected: fresh, commit: true) { try self.authorizeCompletion(token: transaction.token) }
            guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
            let committed = try read(transaction.selection.endpoint.displayUUID)
            guard !expireIfNeeded(), preview?.token == transaction.token else { return false }
            guard try preview?.confirm(token: transaction.token, state: committed) == true else { return false }
            clearPreview()
            setError(nil)
            setStatus("Output color mode kept for this login session.")
            return true
        } catch {
            _ = restore(originalFailure: "Output color mode could not be kept: \(error.localizedDescription)")
            return false
        }
    }

    @discardableResult
    func revert() -> Bool {
        guard hasPending else { return true }
        return restore()
    }

    @discardableResult
    func shutdown() -> Bool {
        isShuttingDown = true
        countdownTask?.cancel()
        countdownTask = nil
        return revert()
    }

    /// Drives the production expiration path without waiting or hardware access.
    func expirePreviewForTesting(token: UUID, elapsedSeconds: Int) {
        advance(token: token, elapsedSeconds: elapsedSeconds)
    }

    private func read(_ displayUUID: String) throws -> ConnectionColorModeState {
        let state = try backend.read(displayUUID: displayUUID)
        guard state.endpoint.displayUUID == displayUUID else { throw ConnectionColorError.contextChanged }
        states[displayUUID] = state
        return state
    }

    private func arm(_ transaction: ConnectionColorPreview) {
        countdownTask?.cancel()
        preview = transaction
        previewStarted = now()
        elapsedSeconds = 0
        publishPending()
        countdownTask = Task { @MainActor [weak self] in
            while true {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard let self, !Task.isCancelled, self.preview?.token == transaction.token,
                      self.preview?.isActive == true else { return }
                if self.expireIfNeeded() { return }
            }
        }
    }

    /// Reading or writing a native mode can block the main actor. Check the
    /// absolute deadline after each call, before the user can confirm it.
    @discardableResult
    private func expireIfNeeded() -> Bool {
        guard let started = previewStarted, let transaction = preview, transaction.isActive else { return false }
        let elapsed = min(previewSeconds, max(0, Int(started.duration(to: now()).components.seconds)))
        let increment = max(0, elapsed - elapsedSeconds)
        elapsedSeconds = elapsed
        advance(token: transaction.token, elapsedSeconds: increment)
        return preview?.token != transaction.token || preview?.isActive != true
    }

    private func advance(token: UUID, elapsedSeconds: Int) {
        guard preview?.token == token, preview?.isActive == true else { return }
        if preview?.advance(token: token, elapsedSeconds: elapsedSeconds) == true {
            _ = restore()
        } else {
            publishPending()
        }
    }

    private func authorizeCompletion(token: UUID) throws {
        // The backend still holds an open configuration. Throw to cancel it
        // first, then the caller can safely restore through a new transaction.
        guard preview?.token == token, preview?.isActive == true, let started = previewStarted,
              now() < started.advanced(by: .seconds(previewSeconds)) else {
            throw ConnectionColorError.unavailable("The output-format preview expired.")
        }
    }

    @discardableResult
    private func restore(originalFailure: String? = nil) -> Bool {
        guard let transaction = preview else { return true }
        countdownTask?.cancel()
        countdownTask = nil
        if transaction.isActive { _ = preview?.requestRollback(token: transaction.token) }
        publishPending()
        do {
            let fresh = try read(transaction.selection.endpoint.displayUUID)
            var restored = fresh
            if fresh.currentMode?.hasSameFormat(as: transaction.selection.originalMode) != true {
                let mode = try transaction.selection.modeToRestore(in: fresh)
                try backend.apply(mode: mode, expected: fresh, commit: true, authorizeCompletion: {})
                restored = try read(transaction.selection.endpoint.displayUUID)
            }
            guard try preview?.completeRollback(token: transaction.token, state: restored) == true else {
                throw ConnectionColorError.readbackMismatch
            }
            clearPreview()
            setError(originalFailure)
            setStatus(originalFailure == nil
                      ? "Previous output color mode restored."
                      : "Output change failed; the previous output color mode was restored.")
            return true
        } catch {
            setError([originalFailure, "Output color mode restoration failed: \(error.localizedDescription) Try Revert again after reconnecting the original display."]
                .compactMap { $0 }.joined(separator: "\n"))
            setStatus(nil)
            publishPending()
            return false
        }
    }

    private func clearPreview() {
        countdownTask?.cancel()
        countdownTask = nil
        preview = nil
        previewDisplayName = nil
        previewStarted = nil
        elapsedSeconds = 0
        onPendingChange?(nil)
    }

    private func publishPending() {
        guard let preview else { onPendingChange?(nil); return }
        let target = previewDisplayName.map { " on " + $0 } ?? ""
        onPendingChange?(PendingDisplayChange(
            title: preview.requiresRollback ? "Restore previous output mode\(target)" : "Keep \(preview.selection.targetMode.label)\(target)?",
            secondsRemaining: preview.secondsRemaining, isRestorationRequired: preview.requiresRollback))
    }

    private func setError(_ message: String?) { errorMessage = message; onError?(message) }
    private func setStatus(_ message: String?) { statusMessage = message; onStatus?(message) }
}
