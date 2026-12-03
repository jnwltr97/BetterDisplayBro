import BetterDisplayBroCore
import Foundation
import XCTest
@testable import BetterDisplayBroLauncher

final class AppCodeIdentityTests: XCTestCase {
    func testRunningProcessMustMatchSelectedReleaseAfterReplacement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func tool(_ path: String, _ arguments: [String]) throws {
            let process = try Process.run(URL(fileURLWithPath: path), arguments: arguments)
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        let source = directory.appendingPathComponent("child.c")
        try Data("#include <unistd.h>\nint main(void) { sleep(30); }".utf8).write(to: source)
        let first = directory.appendingPathComponent("first")
        let second = directory.appendingPathComponent("second")
        try tool("/usr/bin/xcrun", ["clang", source.path, "-o", first.path])
        try tool("/usr/bin/codesign", ["--force", "-s", "-", "-i", "bdb.test.first", first.path])
        try FileManager.default.copyItem(at: first, to: second)
        try tool("/usr/bin/codesign", ["--force", "-s", "-", "-i", "bdb.test.second", second.path])
        let original = try VerifiedLaunchCommand.requirement(hash: VerifiedLaunchCommand.codeHash(at: first))
        let child = try Process.run(first, arguments: [])
        defer {
            child.terminate()
            child.waitUntilExit()
        }
        XCTAssertTrue(runningCodeMatches(pid: child.processIdentifier, expected: original))
        _ = try FileManager.default.replaceItemAt(first, withItemAt: second)
        let replacement = try VerifiedLaunchCommand.requirement(hash: VerifiedLaunchCommand.codeHash(at: first))
        XCTAssertFalse(runningCodeMatches(pid: child.processIdentifier, expected: replacement))
    }
}
