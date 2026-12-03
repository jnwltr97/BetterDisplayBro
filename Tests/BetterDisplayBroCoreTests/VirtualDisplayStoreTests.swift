import Foundation
import XCTest
@testable import BetterDisplayBroCore

final class VirtualDisplayStoreTests: XCTestCase {
    private func withStore(_ body: (VirtualDisplayStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BetterDisplayBro-Virtual-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(VirtualDisplayStore(url: directory.appendingPathComponent("virtual-displays.json")))
    }

    func testRoundTripRetainsIdentityDensityAndFractionalRefresh() throws {
        try withStore { store in
            let screen = VirtualDisplayDefinition(name: "  Studio 🖥  ", width: 2560, height: 1440, refreshRate: 59.94)
            try store.save([screen])
            var expected = screen
            expected.name = "Studio 🖥"
            XCTAssertEqual(try store.load(), [expected])
        }
    }

    func testMissingStoreDoesNotWriteAndDeletingDefinitionsPersists() throws {
        try withStore { store in
            XCTAssertEqual(try store.load(), [])
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
            try store.save([VirtualDisplayDefinition(name: "Temporary", width: 1920, height: 1080)])
            try store.save([])
            XCTAssertEqual(try store.load(), [])
        }
    }

    func testInvalidDefinitionCannotReplaceGoodFile() throws {
        try withStore { store in
            let screen = VirtualDisplayDefinition(name: "Valid", width: 640, height: 480, refreshRate: 24)
            try store.save([screen])
            let original = try Data(contentsOf: store.url)
            for invalid in [
                VirtualDisplayDefinition(name: "", width: 1920, height: 1080),
                VirtualDisplayDefinition(name: "Bad\nname", width: 1920, height: 1080),
                VirtualDisplayDefinition(name: String(repeating: "😀", count: 41), width: 1920, height: 1080),
                VirtualDisplayDefinition(name: "Too wide", width: 4097, height: 1080),
                VirtualDisplayDefinition(name: "Invalid", width: 1920, height: 1080, refreshRate: .nan),
                VirtualDisplayDefinition(name: "Invalid", width: 1920, height: 1080, refreshRate: 121)
            ] {
                XCTAssertThrowsError(try store.save([invalid]))
                XCTAssertEqual(try Data(contentsOf: store.url), original)
            }
            XCTAssertThrowsError(try store.save([screen, screen]))
            XCTAssertEqual(try Data(contentsOf: store.url), original)
        }
    }

    func testCorruptStoreBlocksSubsequentSaveAndRetainsEvidence() throws {
        try withStore { store in
            try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let original = Data("{broken".utf8)
            try original.write(to: store.url)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save([]))
            XCTAssertEqual(try Data(contentsOf: store.url), original)
        }
    }

    func testLoadRejectsInvalidAndDuplicateDefinitions() throws {
        try withStore { store in
            try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let screen = VirtualDisplayDefinition(name: "Valid", width: 1920, height: 1080)
            try JSONEncoder().encode([screen, screen]).write(to: store.url)
            XCTAssertThrowsError(try store.load())
            var invalid = screen
            invalid.height = 0
            try JSONEncoder().encode([invalid]).write(to: store.url)
            XCTAssertThrowsError(try store.load())
        }
    }

    func testStaleDefinitionWriterCannotDiscardANewerSavedScreen() throws {
        try withStore { store in
            let original = VirtualDisplayDefinition(name: "Original", width: 1920, height: 1080)
            let added = VirtualDisplayDefinition(name: "Other instance", width: 2560, height: 1440)
            try store.save([original], replacing: [])
            try store.save([original, added], replacing: [original])
            XCTAssertThrowsError(try store.save([], replacing: [original]))
            XCTAssertEqual(try store.load(), [original, added])
        }
    }
}
