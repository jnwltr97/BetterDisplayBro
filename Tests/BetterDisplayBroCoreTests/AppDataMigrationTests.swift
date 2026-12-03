import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class AppDataMigrationTests: XCTestCase {
    func testCopiesKnownStoresWithoutChangingLegacyFilesOrOverwritingNewData() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("legacy")
        let current = root.appendingPathComponent("current")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let scene = Data("legacy scene bytes".utf8)
        let virtual = Data("legacy virtual bytes".utf8)
        try scene.write(to: legacy.appendingPathComponent("scenes.json"))
        try virtual.write(to: legacy.appendingPathComponent("virtual-displays.json"))
        try Data("private unrelated data".utf8).write(to: legacy.appendingPathComponent("unrelated.json"))
        try AppDataMigration.copyLegacyStores(from: legacy, to: current)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("scenes.json")), scene)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("virtual-displays.json")), virtual)
        XCTAssertFalse(FileManager.default.fileExists(atPath: current.appendingPathComponent("unrelated.json").path))
        let newer = Data("newer scene bytes".utf8)
        let newerVirtual = Data("newer virtual bytes".utf8)
        try newer.write(to: current.appendingPathComponent("scenes.json"))
        try newerVirtual.write(to: current.appendingPathComponent("virtual-displays.json"))
        try AppDataMigration.copyLegacyStores(from: legacy, to: current)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("scenes.json")), newer)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("virtual-displays.json")), newerVirtual)
        XCTAssertEqual(try Data(contentsOf: legacy.appendingPathComponent("scenes.json")), scene)
    }

    func testInterruptedCopyCanRetryWithoutReplacingAnAlreadyCopiedScene() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("legacy")
        let current = root.appendingPathComponent("current")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let scene = Data("saved scene".utf8)
        try scene.write(to: legacy.appendingPathComponent("scenes.json"))
        let broken = legacy.appendingPathComponent("virtual-displays.json")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        XCTAssertThrowsError(try AppDataMigration.copyLegacyStores(from: legacy, to: current))
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("scenes.json")), scene)
        let updated = Data("updated after copy".utf8)
        try updated.write(to: current.appendingPathComponent("scenes.json"))
        try FileManager.default.removeItem(at: broken)
        let virtual = Data("saved virtual".utf8)
        try virtual.write(to: broken)
        try AppDataMigration.copyLegacyStores(from: legacy, to: current)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("scenes.json")), updated)
        XCTAssertEqual(try Data(contentsOf: current.appendingPathComponent("virtual-displays.json")), virtual)
    }

    func testNoLegacyFilesCreatesNoNewDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let destination = root.appendingPathComponent("current")
        try AppDataMigration.copyLegacyStores(from: root.appendingPathComponent("missing"), to: destination)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testPreferencesCopyOnlyKnownKeysAndPreserveExplicitNewValues() {
        let data = Data("saved aliases and favorites".utf8)
        let result = AppDataMigration.legacyPreferences([
            "craftAppearance": "dark", "globalShortcutsEnabled": false,
            "displayCraft.displayPreferences.v1": data, "unrelated": "ignored"
        ], existing: ["craftAppearance": "light"])
        XCTAssertNil(result["craftAppearance"])
        XCTAssertNil(result["unrelated"])
        XCTAssertEqual(result["globalShortcutsEnabled"] as? Bool, false)
        XCTAssertEqual(result["betterDisplayBro.displayPreferences.v1"] as? Data, data)
    }
}
