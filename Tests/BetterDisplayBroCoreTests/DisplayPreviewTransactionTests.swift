import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class DisplayPreviewTransactionTests: XCTestCase {
    func testUnconfirmedPreviewRestoresOriginalExactlyOnceAtDeadline() {
        let original = UUID()
        var preview = DisplayPreviewTransaction(title: "Resolution", originalState: original, secondsRemaining: 2)
        let token = preview.token
        XCTAssertNil(preview.advance(token: token))
        XCTAssertEqual(preview.secondsRemaining, 1)
        XCTAssertTrue(preview.isActive)
        XCTAssertEqual(preview.advance(token: token), original)
        XCTAssertEqual(preview.secondsRemaining, 0)
        XCTAssertFalse(preview.isActive)
        XCTAssertNil(preview.advance(token: token))
        XCTAssertNil(preview.revert())
    }

    func testKeepPreventsLaterTimerFromRestoringOriginal() {
        var preview = DisplayPreviewTransaction(title: "Scene", originalState: UUID(), secondsRemaining: 2)
        let token = preview.token
        XCTAssertTrue(preview.confirm(token: token))
        XCTAssertFalse(preview.confirm(token: token))
        XCTAssertNil(preview.advance(token: token))
        XCTAssertNil(preview.advance(token: token))
        XCTAssertNil(preview.revert())
        XCTAssertFalse(preview.isActive)
    }

    func testStaleTimerCannotAdvanceOrConfirmNewPreview() {
        let old = DisplayPreviewTransaction(title: "Old", originalState: UUID())
        var current = DisplayPreviewTransaction(title: "New", originalState: UUID(), secondsRemaining: 3)
        XCTAssertNil(current.advance(token: old.token))
        XCTAssertFalse(current.confirm(token: old.token))
        XCTAssertEqual(current.secondsRemaining, 3)
        XCTAssertTrue(current.isActive)
    }

    func testExplicitRevertRestoresBeforeDeadlineAndInvalidatesTimer() {
        let original = ["monitor-a": Int32(37), "monitor-b": Int32(58)]
        var preview = DisplayPreviewTransaction(title: "Scene", originalState: original)
        XCTAssertEqual(preview.revert(), original)
        XCTAssertFalse(preview.isActive)
        XCTAssertNil(preview.advance(token: preview.token))
        XCTAssertNil(preview.revert())
    }

    func testNonpositiveDurationStillAllowsOneRollbackTick() {
        var preview = DisplayPreviewTransaction(title: "Mode", originalState: 42, secondsRemaining: -1)
        XCTAssertEqual(preview.secondsRemaining, 1)
        XCTAssertEqual(preview.advance(token: preview.token), 42)
    }

    func testElapsedTimeExpiresImmediatelyAfterSleepOrMainThreadStall() {
        var preview = DisplayPreviewTransaction(title: "Mode", originalState: 42)
        XCTAssertEqual(preview.advance(token: preview.token, elapsedSeconds: .max), 42)
        XCTAssertEqual(preview.secondsRemaining, 0)
        XCTAssertNil(preview.advance(token: preview.token, elapsedSeconds: .max))
    }

    func testNonpositiveElapsedTimeCannotExtendOrExpirePreview() {
        var preview = DisplayPreviewTransaction(title: "Mode", originalState: 42)
        XCTAssertNil(preview.advance(token: preview.token, elapsedSeconds: -1))
        XCTAssertNil(preview.advance(token: preview.token, elapsedSeconds: 0))
        XCTAssertEqual(preview.secondsRemaining, 15)
    }
}
