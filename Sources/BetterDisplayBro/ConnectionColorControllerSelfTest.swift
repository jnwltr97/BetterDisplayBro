import BetterDisplayBroCore
import Foundation

/// Exercises the production coordinator exclusively through an in-memory
/// backend. It never invokes a native display API or modifies hardware.
@MainActor
enum ConnectionColorControllerSelfTest {
    static func run() throws {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else {
                throw NSError(domain: "BetterDisplayBroOutputModeSelfTest", code: checks + 1,
                              userInfo: [NSLocalizedDescriptionKey: message])
            }
            checks += 1
        }
        func fixture() -> (OutputModeTestBackend, ConnectionColorController) {
            let backend = OutputModeTestBackend()
            return (backend, ConnectionColorController(backend: backend))
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            controller.refresh(displayUUIDs: [backend.uuid])
            try check(backend.writes.isEmpty && controller.state(for: backend.uuid)?.currentMode == backend.original,
                      "Construction and discovery must not write native modes")
            try check(!controller.apply(displayUUID: backend.uuid, targetID: "not-advertised") && backend.writes.isEmpty,
                      "An unadvertised output format must fail before any write")
            var pending: PendingDisplayChange?
            controller.onPendingChange = { pending = $0 }
            backend.beforeApply = { _, _ in
                try check(pending?.secondsRemaining == 15 && pending?.isRestorationRequired == false && controller.hasPending,
                          "Rollback state and visible countdown must be armed before the first write")
            }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Advertised ten-bit preview must apply")
            try check(backend.writes.count == 1 && backend.writes[0].commit == false && backend.live.currentMode == backend.target,
                      "The initial output-mode write must be app-scoped")
            let writes = backend.writes.count
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.original.id) && backend.writes.count == writes,
                      "A second selection cannot overwrite a pending rollback")
            backend.beforeApply = nil
            try check(controller.revert() && !controller.hasPending && pending == nil && backend.live.currentMode == backend.original,
                      "Revert restores and verifies the exact original output format")
            try check(backend.writes.last?.commit == true, "Restoration must commit the original format for this session")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Keep fixture preview failed")
            let token = controller.preview!.token
            try check(controller.keep() && !controller.hasPending && backend.live.currentMode == backend.target,
                      "Keep verifies and commits the selected complete format")
            try check(backend.writes.count == 2 && backend.writes.last?.commit == true, "Keep must perform a session-scoped commit")
            controller.expirePreviewForTesting(token: token, elapsedSeconds: 15)
            try check(controller.revert() && backend.writes.count == 2 && backend.live.currentMode == backend.target,
                      "An accepted preview cannot be reverted by an old timer")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Timeout fixture preview failed")
            let token = controller.preview!.token
            controller.expirePreviewForTesting(token: token, elapsedSeconds: 14)
            try check(controller.hasPending && controller.preview?.secondsRemaining == 1 && backend.writes.count == 1,
                      "Countdown must retain the preview before its deadline")
            controller.expirePreviewForTesting(token: token, elapsedSeconds: 1)
            try check(!controller.hasPending && backend.live.currentMode == backend.original && backend.writes.count == 2,
                      "Timeout must restore the original format exactly once")
            controller.expirePreviewForTesting(token: token, elapsedSeconds: Int.max)
            try check(backend.writes.count == 2, "Expired timer events cannot repeat a rollback")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Stale-token fixture preview failed")
            let oldToken = controller.preview!.token
            try check(controller.revert(), "Stale-token fixture restoration failed")
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Second stale-token fixture preview failed")
            controller.expirePreviewForTesting(token: oldToken, elapsedSeconds: Int.max)
            try check(controller.hasPending && backend.live.currentMode == backend.target && backend.writes.count == 3,
                      "A stale countdown cannot restore a newer selection")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            backend.afterApply = { mode, commit in
                if mode == backend.target && !commit { throw OutputModeTestBackend.failure("Native write failed after changing the signal") }
            }
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "A partial native failure cannot report success")
            try check(!controller.hasPending && backend.live.currentMode == backend.original && backend.writes.count == 2,
                      "A partially applied failed write must immediately restore the retained original")
            try check(controller.errorMessage != nil, "A recovered native failure must remain visible to the user")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            backend.afterApply = { mode, commit in
                if mode == backend.target && !commit { backend.setCurrent(backend.limitedTarget) }
            }
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Mismatching native readback cannot report success")
            try check(!controller.hasPending && backend.live.currentMode == backend.original && backend.writes.count == 2,
                      "Readback with ten bits but the wrong range must trigger exact rollback")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Retry fixture preview failed")
            var pending: PendingDisplayChange?
            controller.onPendingChange = { pending = $0 }
            backend.beforeApply = { mode, commit in
                if mode == backend.original && commit { throw OutputModeTestBackend.failure("Temporary restore failure") }
            }
            try check(!controller.revert() && controller.hasPending && controller.preview?.requiresRollback == true
                      && pending?.isRestorationRequired == true && pending?.secondsRemaining == 0,
                      "A failed restoration must retain recovery and a Retry Revert banner")
            let failedWrites = backend.writes.count
            try check(!controller.keep() && backend.writes.count == failedWrites, "Keep cannot discard a failed restoration")
            backend.beforeApply = nil
            try check(controller.revert() && !controller.hasPending && backend.live.currentMode == backend.original,
                      "Retry Revert must reuse the retained exact original format")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Disconnect fixture preview failed")
            backend.disconnected = true
            try check(!controller.revert() && controller.hasPending && backend.writes.count == 1,
                      "A disconnected endpoint must retain recovery without writing elsewhere")
            backend.disconnected = false
            let renewedOriginal = ConnectionColorMode(id: "new-eight-id", bitDepth: 8, encoding: .rgb, range: .full, eotf: .sdr)
            let renewedTarget = ConnectionColorMode(id: "new-ten-id", bitDepth: 10, encoding: .rgb, range: .full, eotf: .sdr)
            backend.replace(current: renewedTarget, modes: [renewedOriginal, renewedTarget], configuration: "reconnected-context")
            try check(controller.revert() && !controller.hasPending && backend.live.currentMode == renewedOriginal,
                      "Reconnect to the same verified endpoint may re-resolve the exact original tuple under a new native ID")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Identity fixture preview failed")
            let originalEndpoint = backend.live.endpoint
            backend.replace(endpoint: ConnectionColorEndpoint(displayUUID: backend.uuid, endpointID: "recycled-endpoint"))
            try check(!controller.revert() && controller.hasPending && backend.writes.count == 1,
                      "The same display UUID on a different backend endpoint cannot receive rollback writes")
            backend.replace(endpoint: originalEndpoint)
            try check(controller.revert() && !controller.hasPending, "Recovery must remain available when the original endpoint returns")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Commit-failure fixture preview failed")
            backend.afterApply = { mode, commit in
                if mode == backend.target && commit { throw OutputModeTestBackend.failure("Commit failed after applying") }
            }
            try check(!controller.keep() && !controller.hasPending && backend.live.currentMode == backend.original,
                      "A partially failed session commit must restore the original format")
            try check(backend.writes.count == 3 && backend.writes.last?.mode == backend.original,
                      "Commit failure recovery must write and verify the captured original tuple")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            backend.afterApply = { mode, commit in
                if mode == backend.target && !commit, let token = controller.preview?.token {
                    controller.expirePreviewForTesting(token: token, elapsedSeconds: 15)
                }
            }
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.target.id)
                      && !controller.hasPending && backend.live.currentMode == backend.original,
                      "Expiration during a native preview write must restore before the call reports success")
        }

        do {
            let (backend, controller) = fixture()
            defer { controller.shutdown() }
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Expired-commit fixture preview failed")
            backend.afterApply = { mode, commit in
                if mode == backend.target && commit, let token = controller.preview?.token {
                    controller.expirePreviewForTesting(token: token, elapsedSeconds: 15)
                }
            }
            try check(!controller.keep() && !controller.hasPending && backend.live.currentMode == backend.original,
                      "Expiration during a session commit cannot accept an overdue output preview")
        }

        do {
            let (backend, controller) = fixture()
            backend.beforeRead = { count in
                if count == 2 { backend.replace(modes: [backend.original]) }
            }
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.target.id) && backend.writes.isEmpty && !controller.hasPending,
                      "A target that disappears between capture and the final preflight cannot be written")
            controller.shutdown()
        }

        do {
            let (backend, controller) = fixture()
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Shutdown fixture preview failed")
            try check(controller.shutdown() && !controller.hasPending && backend.live.currentMode == backend.original,
                      "Shutdown must restore an unconfirmed native output change")
            let writes = backend.writes.count
            try check(!controller.apply(displayUUID: backend.uuid, targetID: backend.target.id) && backend.writes.count == writes,
                      "A shut down coordinator cannot begin another output write")
        }
        do {
            let backend = OutputModeTestBackend()
            var now = ContinuousClock().now
            let controller = ConnectionColorController(backend: backend, now: { now })
            try check(controller.apply(displayUUID: backend.uuid, targetID: backend.target.id), "Prepared output fixture preview failed")
            backend.beforeApply = { mode, commit in
                if commit && mode == backend.target { now = now.advanced(by: .seconds(16)) }
            }
            try check(!controller.keep() && !controller.hasPending && backend.live.currentMode == backend.original &&
                      !backend.writes.contains { $0.commit && $0.mode == backend.target },
                      "An output confirmation expiring during native preparation must never write the target for the session")
            controller.shutdown()
        }
        print("Output color-mode controller self-test passed: \(checks) checks; no hardware changed.")
    }
}

@MainActor
private final class OutputModeTestBackend: ConnectionColorBackend {
    struct Write {
        let mode: ConnectionColorMode
        let commit: Bool
    }

    let uuid = "output-self-test-display"
    let original = ConnectionColorMode(id: "eight", bitDepth: 8, encoding: .rgb, range: .full, eotf: .sdr)
    let target = ConnectionColorMode(id: "ten", bitDepth: 10, encoding: .rgb, range: .full, eotf: .sdr)
    let limitedTarget = ConnectionColorMode(id: "ten-limited", bitDepth: 10, encoding: .rgb, range: .limited, eotf: .sdr)
    var live: ConnectionColorModeState
    var writes: [Write] = []
    var reads = 0
    var disconnected = false
    var beforeRead: ((Int) throws -> Void)?
    var beforeApply: ((ConnectionColorMode, Bool) throws -> Void)?
    var afterApply: ((ConnectionColorMode, Bool) throws -> Void)?

    init() {
        live = ConnectionColorModeState(endpoint: ConnectionColorEndpoint(displayUUID: uuid, endpointID: "self-test-native-endpoint"),
                                        configurationID: "self-test-context", currentMode: original,
                                        supportedModes: [original, target, limitedTarget])
    }

    func read(displayUUID: String) throws -> ConnectionColorModeState {
        reads += 1
        try beforeRead?(reads)
        guard !disconnected, displayUUID == uuid else { throw Self.failure("Display disconnected") }
        return live
    }

    func apply(mode: ConnectionColorMode, expected: ConnectionColorModeState, commit: Bool,
               authorizeCompletion: () throws -> Void) throws {
        guard !disconnected, live == expected else { throw ConnectionColorError.contextChanged }
        guard try live.advertisedMode(id: mode.id) == mode else { throw ConnectionColorError.unsupportedMode }
        try beforeApply?(mode, commit)
        guard !disconnected, live == expected else { throw ConnectionColorError.contextChanged }
        try authorizeCompletion()
        writes.append(Write(mode: mode, commit: commit))
        setCurrent(mode)
        try afterApply?(mode, commit)
    }

    func setCurrent(_ mode: ConnectionColorMode) { replace(current: mode) }

    func replace(current: ConnectionColorMode? = nil, modes: [ConnectionColorMode]? = nil,
                 configuration: String? = nil, endpoint: ConnectionColorEndpoint? = nil) {
        live = ConnectionColorModeState(endpoint: endpoint ?? live.endpoint, configurationID: configuration ?? live.configurationID,
                                        currentMode: current ?? live.currentMode, supportedModes: modes ?? live.supportedModes)
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "BetterDisplayBroOutputModeTestBackend", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
