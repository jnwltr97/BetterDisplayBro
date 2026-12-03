import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class SceneStoreTests: XCTestCase {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("BetterDisplayBroTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("nested/scenes.json")
    }

    private func clean(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent())
    }

    func testMissingStoreReturnsEmptyWithoutCreatingFile() throws {
        let url = temporaryURL()
        defer { clean(url) }
        XCTAssertEqual(try SceneStore(url: url).load(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSceneRoundTripPreservesIdentityModeAndExactDate() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let mode = DisplayMode(id: 91, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 59.94)
        let scene = DisplayScene(
            name: "Focus 🌙", createdAt: Date(timeIntervalSinceReferenceDate: 751_234_567.123456),
            displays: [SceneDisplay(uuid: "stable-display-id", name: "Desk monitor", mode: mode, brightness: 0.65, warmth: 0.3)]
        )
        let store = SceneStore(url: url)
        try store.save([scene])
        XCTAssertEqual(try store.load(), [scene])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testReplacingSavedScenesDoesNotAppendOrRetainDeletedScenes() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let store = SceneStore(url: url)
        try store.save([DisplayScene(name: "Old", displays: [])])
        let replacement = DisplayScene(name: "New", displays: [])
        try store.save([replacement])
        XCTAssertEqual(try store.load(), [replacement])
        try store.save([])
        XCTAssertEqual(try store.load(), [])
    }

    func testCorruptJSONThrowsAndLeavesEvidenceUntouched() throws {
        let url = temporaryURL()
        defer { clean(url) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("{ broken JSON".utf8)
        try original.write(to: url)
        XCTAssertThrowsError(try SceneStore(url: url).load())
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testWrongSchemaThrowsRatherThanSilentlyDiscardingScenes() throws {
        let url = temporaryURL()
        defer { clean(url) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[{\"name\":\"Missing identity\"}]".utf8).write(to: url)
        XCTAssertThrowsError(try SceneStore(url: url).load())
    }

    func testDecodeClampsUnsafeAdjustmentValues() throws {
        let json = Data("{\"uuid\":\"stable\",\"name\":\"Monitor\",\"brightness\":-100,\"warmth\":9}".utf8)
        let display = try JSONDecoder().decode(SceneDisplay.self, from: json)
        XCTAssertEqual(display.brightness, 0.15)
        XCTAssertEqual(display.warmth, 1)
        XCTAssertNil(display.layout, "Old scenes remain compatible without a layout field")
    }

    func testSceneRoundTripPreservesLayoutAndStableMirrorSource() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let display = SceneDisplay(uuid: "monitor", name: "Desk", layout: SceneLayout(x: -2560, y: 80, mirrorSourceUUID: "source"))
        let scene = DisplayScene(name: "Full workspace", displays: [display])
        let store = SceneStore(url: url)
        try store.save([scene])
        XCTAssertEqual(try store.load(), [scene])
    }

    func testSaveNormalizesValuesMutatedAfterInitialization() throws {
        let url = temporaryURL()
        defer { clean(url) }
        var display = SceneDisplay(uuid: "stable", name: "Monitor")
        display.brightness = -10
        display.warmth = 10
        let store = SceneStore(url: url)
        try store.save([DisplayScene(name: "Unsafe values", displays: [display])])
        let saved = try XCTUnwrap(store.load().first?.displays.first)
        XCTAssertEqual(saved.brightness, 0.15)
        XCTAssertEqual(saved.warmth, 1)
    }

    func testDecodeRejectsWrongValueTypes() {
        let json = Data("{\"uuid\":\"stable\",\"name\":\"Monitor\",\"brightness\":\"dark\",\"warmth\":0}".utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SceneDisplay.self, from: json))
    }

    func testUUIDResolutionSurvivesRuntimeIDChangesAndDuplicateNames() {
        let saved = SceneDisplay(uuid: "monitor-b", name: "Same name")
        let a = DisplayInfo(id: 1, uuid: "monitor-a", name: "Same name")
        let b = DisplayInfo(id: 234, uuid: "monitor-b", name: "Same name")
        XCTAssertEqual(saved.resolve(in: [a, b])?.id, 234)
        XCTAssertNil(saved.resolve(in: [a]))
    }

    func testAmbiguousOrEmptyIdentityDoesNotSelectArbitraryMonitor() {
        let a = DisplayInfo(id: 1, uuid: "duplicate", name: "A")
        let b = DisplayInfo(id: 2, uuid: "duplicate", name: "B")
        XCTAssertNil(SceneDisplay(uuid: "duplicate", name: "A").resolve(in: [a, b]))
        XCTAssertNil(SceneDisplay(uuid: "", name: "A").resolve(in: [DisplayInfo(id: 1, uuid: "", name: "A")]))
    }

    func testSaveDoesNotOverwriteAnUnreadableExistingStore() throws {
        let url = temporaryURL()
        defer { clean(url) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("{ corrupt scenes, keep for recovery".utf8)
        try original.write(to: url)
        XCTAssertThrowsError(try SceneStore(url: url).save([DisplayScene(name: "New", displays: [])]))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testSaveRejectsAStaleAppInstanceWithoutLosingNewerScenes() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let store = SceneStore(url: url)
        let original = DisplayScene(name: "Original", displays: [])
        try store.save([original], replacing: [])
        let newer = DisplayScene(name: "Other instance", displays: [])
        try store.save([original, newer], replacing: [original])
        XCTAssertThrowsError(try store.save([], replacing: [original])) { error in
            XCTAssertEqual(error as? SceneValidationError, .changedOnDisk)
        }
        XCTAssertEqual(try store.load(), [original, newer])
    }

    func testTopologyValidationRejectsDuplicateDisplaysAndMirrorCycles() throws {
        let a = SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        let b = SceneDisplay(uuid: "b", name: "B", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "a"))
        XCTAssertThrowsError(try DisplayScene(name: "Cycle", displays: [a, b]).validate()) { error in
            XCTAssertEqual(error as? SceneValidationError, .cyclicMirroring)
        }
        XCTAssertThrowsError(try DisplayScene(name: "Duplicate", displays: [a, a]).validate()) { error in
            XCTAssertEqual(error as? SceneValidationError, .duplicateDisplayIdentity)
        }
        let selfMirror = SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "a"))
        XCTAssertThrowsError(try DisplayScene(name: "Self", displays: [selfMirror]).validate())
        XCTAssertNoThrow(try DisplayScene(name: "Valid mirror", displays: [a]).validate())
    }

    func testDuplicateSceneIdentityIsRejectedBeforeReplacingFile() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let store = SceneStore(url: url)
        let original = DisplayScene(name: "Original", displays: [])
        try store.save([original])
        XCTAssertThrowsError(try store.save([original, original]))
        XCTAssertEqual(try store.load(), [original])
    }

    func testPartialSceneRejectsCycleThroughRetainedLiveMirror() {
        let scene = DisplayScene(name: "Partial", displays: [
            SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        ])
        XCTAssertNoThrow(try scene.validate(), "The saved scene alone has no cycle")
        XCTAssertThrowsError(try scene.validate(connectedDisplayUUIDs: ["a", "b"], currentMirrorSources: ["b": "a"])) { error in
            XCTAssertEqual(error as? SceneValidationError, .cyclicMirroring)
        }
    }

    func testSceneWithoutLayoutPreservesLiveMirrorWhenValidating() {
        let scene = DisplayScene(name: "Mixed", displays: [
            SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b")),
            SceneDisplay(uuid: "b", name: "B")
        ])
        XCTAssertThrowsError(try scene.validate(connectedDisplayUUIDs: ["a", "b"], currentMirrorSources: ["b": "a"]))
    }

    func testExplicitExtensionRemovesLiveEdgeBeforeValidating() {
        let scene = DisplayScene(name: "Swap source", displays: [
            SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b")),
            SceneDisplay(uuid: "b", name: "B", layout: SceneLayout(x: 2560, y: 0))
        ])
        XCTAssertNoThrow(try scene.validate(connectedDisplayUUIDs: ["a", "b"], currentMirrorSources: ["b": "a"]))
    }

    func testDisconnectedSavedDisplayDoesNotChangeLiveTopology() {
        let scene = DisplayScene(name: "Disconnected", displays: [
            SceneDisplay(uuid: "a", name: "A", layout: SceneLayout(x: 0, y: 0, mirrorSourceUUID: "b"))
        ])
        XCTAssertNoThrow(try scene.validate(connectedDisplayUUIDs: ["b", "c"], currentMirrorSources: ["b": "a"]))
    }

    func testConcurrentWritersCannotBothReplaceTheSameRevision() throws {
        let url = temporaryURL()
        defer { clean(url) }
        let store = SceneStore(url: url)
        let outcomes = WriteOutcomes()
        DispatchQueue.concurrentPerform(iterations: 2) { index in
            do {
                try store.save([DisplayScene(name: "Writer \(index)", displays: [])], replacing: [])
                outcomes.record(success: true)
            } catch { outcomes.record(success: false) }
        }
        XCTAssertEqual(outcomes.successes, 1)
        XCTAssertEqual(outcomes.failures, 1)
        XCTAssertEqual(try store.load().count, 1)
    }
}

private final class WriteOutcomes: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var successes = 0
    private(set) var failures = 0

    func record(success: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if success { successes += 1 } else { failures += 1 }
    }
}
