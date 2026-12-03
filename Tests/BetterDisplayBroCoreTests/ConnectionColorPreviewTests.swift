import XCTest
@testable import BetterDisplayBroCore

final class ConnectionColorPreviewTests: XCTestCase {
    private let endpoint = ConnectionColorEndpoint(displayUUID: "display-a", endpointID: "dcp-service-a")
    private let original = ConnectionColorMode(id: "eight", bitDepth: 8, encoding: .rgb, range: .full, eotf: .sdr)
    private let target = ConnectionColorMode(id: "ten", bitDepth: 10, encoding: .rgb, range: .full, eotf: .sdr)

    private func state(current: ConnectionColorMode? = nil) -> ConnectionColorModeState {
        ConnectionColorModeState(endpoint: endpoint, configurationID: "context", currentMode: current ?? original,
                                 supportedModes: [original, target])
    }

    private func preview(seconds: Int = 15) throws -> ConnectionColorPreview {
        ConnectionColorPreview(selection: try ConnectionColorSelection(state: state(), targetID: target.id), secondsRemaining: seconds)
    }

    func testTimeoutRequestsRollbackExactlyOnceAndRetainsOriginal() throws {
        var preview = try preview(seconds: 2)
        XCTAssertFalse(preview.advance(token: preview.token))
        XCTAssertEqual(preview.secondsRemaining, 1)
        XCTAssertTrue(preview.advance(token: preview.token))
        XCTAssertEqual(preview.phase, .restorationRequired)
        XCTAssertTrue(preview.requiresRollback)
        XCTAssertEqual(preview.selection.originalMode, original)
        XCTAssertFalse(preview.advance(token: preview.token))
        XCTAssertFalse(preview.requestRollback(token: preview.token))
        XCTAssertFalse(try preview.confirm(token: preview.token, state: state(current: target)))
    }

    func testConfirmedPreviewCannotLaterRevertOrExpire() throws {
        var preview = try preview()
        XCTAssertTrue(try preview.confirm(token: preview.token, state: state(current: target)))
        XCTAssertEqual(preview.phase, .kept)
        XCTAssertEqual(preview.secondsRemaining, 0)
        XCTAssertFalse(preview.advance(token: preview.token, elapsedSeconds: .max))
        XCTAssertFalse(preview.requestRollback(token: preview.token))
        XCTAssertFalse(try preview.completeRollback(token: preview.token, state: state()))
    }

    func testStaleTokenCannotExpireKeepOrRevertNewTransaction() throws {
        let old = try preview()
        var current = try preview(seconds: 3)
        XCTAssertFalse(current.advance(token: old.token, elapsedSeconds: .max))
        XCTAssertFalse(try current.confirm(token: old.token, state: state(current: target)))
        XCTAssertFalse(current.requestRollback(token: old.token))
        XCTAssertEqual(current.phase, .previewing)
        XCTAssertEqual(current.secondsRemaining, 3)
    }

    func testFailedKeepReadbackLeavesCountdownAndRollbackIntact() throws {
        var preview = try preview(seconds: 2)
        XCTAssertThrowsError(try preview.confirm(token: preview.token, state: state()))
        XCTAssertEqual(preview.phase, .previewing)
        XCTAssertEqual(preview.secondsRemaining, 2)
        XCTAssertTrue(preview.advance(token: preview.token, elapsedSeconds: 2))
        XCTAssertTrue(preview.requiresRollback)
    }

    func testFailedRollbackReadbackRetainsRecoveryForRetry() throws {
        var preview = try preview()
        XCTAssertTrue(preview.requestRollback(token: preview.token))
        XCTAssertThrowsError(try preview.completeRollback(token: preview.token, state: state(current: target)))
        XCTAssertEqual(preview.phase, .restorationRequired)
        XCTAssertEqual(try preview.selection.modeToRestore(in: state(current: target)), original)
        XCTAssertTrue(try preview.completeRollback(token: preview.token, state: state()))
        XCTAssertEqual(preview.phase, .restored)
        XCTAssertFalse(preview.requiresRollback)
        XCTAssertFalse(try preview.completeRollback(token: preview.token, state: state()))
    }

    func testSleepAndNonpositiveElapsedTimeCannotExtendPreview() throws {
        var preview = try preview()
        XCTAssertFalse(preview.advance(token: preview.token, elapsedSeconds: -2))
        XCTAssertFalse(preview.advance(token: preview.token, elapsedSeconds: 0))
        XCTAssertEqual(preview.secondsRemaining, 15)
        XCTAssertTrue(preview.advance(token: preview.token, elapsedSeconds: .max))
        XCTAssertEqual(preview.secondsRemaining, 0)
    }

    func testStaleRollbackCompletionCannotClearPendingRecovery() throws {
        let old = try preview()
        var current = try preview()
        XCTAssertTrue(current.requestRollback(token: current.token))
        XCTAssertFalse(try current.completeRollback(token: old.token, state: state()))
        XCTAssertEqual(current.phase, .restorationRequired)
    }
}
